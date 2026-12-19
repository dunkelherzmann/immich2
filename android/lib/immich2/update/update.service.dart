// Immich²: updating itself from GitHub Releases (SPECIFICATION.md, "Updating itself"): asks GitHub's API for the
// newest release, downloads its APK into the app's own cache, checks it (release.dart) and hands it to Android's
// installer (Kotlin `Immich2Installer`). It only reads from GitHub.
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/app/settings.drift.dart';
import 'package:immich_mobile/immich2/update/release.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Where the app asks; a test build is pointed at a local mock with `--dart-define=IMMICH2_UPDATE_URL=…`.
const _updateUrl = String.fromEnvironment('IMMICH2_UPDATE_URL', defaultValue: kImmich2LatestReleaseUrl);

const _askTimeout = Duration(seconds: 30);
const _stallTimeout = Duration(seconds: 60);

final immich2UpdateServiceProvider = Provider<Immich2UpdateService>(
  (ref) => Immich2UpdateService(
    client: http.Client(),
    store: Immich2DriftUpdateStore(ref.watch(driftProvider)),
    installer: const Immich2ChannelInstaller(),
    ownVersion: () async => (await PackageInfo.fromPlatform()).version,
    cacheDir: () async => Directory('${(await getTemporaryDirectory()).path}/immich2-update'),
  ),
);

/// When the app last checked and which version Skip this version passed over.
abstract class Immich2UpdateStore {
  Future<DateTime?> lastChecked();
  Future<void> setLastChecked(DateTime value);
  Future<String?> skipped();
  Future<void> setSkipped(String version);
}

/// Android's side: what an APK (or the running app) is, and the installer.
abstract class Immich2Installer {
  Future<Immich2ApkIdentity> inspect(String path);
  Future<Immich2ApkIdentity> self();

  /// Hands the APK to Android's PackageInstaller and completes once Android has answered: null when installed (the
  /// app is normally closed before that), '' when the user cancelled Android's prompt, otherwise Android's reason.
  Future<String?> install(String path);
}

/// What a check found.
sealed class Immich2Found {
  const Immich2Found();
}

class Immich2UpToDate extends Immich2Found {
  const Immich2UpToDate();
}

class Immich2Newer extends Immich2Found {
  final Immich2Release release;

  /// Skip this version passed over it.
  final bool skipped;
  const Immich2Newer(this.release, {required this.skipped});
}

/// A check that got no usable answer, in words: [status] is GitHub's HTTP status, null when it didn't answer.
class Immich2CheckFailed implements Exception {
  final int? status;
  const Immich2CheckFailed([this.status]);
}

/// The release has no APK, or several.
class Immich2NoApk implements Exception {
  const Immich2NoApk();
}

/// A download that failed; [reason] in words (the network's or the disk's).
class Immich2DownloadFailed implements Exception {
  final String reason;
  const Immich2DownloadFailed(this.reason);
}

/// A downloaded APK the checks refused; it was deleted.
class Immich2Refused implements Exception {
  final Immich2Refusal refusal;
  const Immich2Refused(this.refusal);
}

/// Stops a running download.
class Immich2Cancel {
  final _done = Completer<void>();
  bool get isCancelled => _done.isCompleted;
  void cancel() => _done.isCompleted ? null : _done.complete();
}

class Immich2UpdateService {
  final http.Client client;
  final Immich2UpdateStore store;
  final Immich2Installer installer;
  final Future<String> Function() ownVersion;
  final Future<Directory> Function() cacheDir;
  final String url;

  /// The most a download may bring when the release names no size ([kImmich2MaxApkBytes]).
  final int maxBytes;

  Immich2UpdateService({
    required this.client,
    required this.store,
    required this.installer,
    required this.ownVersion,
    required this.cacheDir,
    this.url = _updateUrl,
    this.maxBytes = kImmich2MaxApkBytes,
  });

  /// Whether the check at start is due (a day since the last one).
  Future<bool> due(DateTime now) async => immich2CheckDue(await store.lastChecked(), now);

  /// Asks GitHub for the newest release. Throws [Immich2CheckFailed] when there is no usable answer.
  Future<Immich2Found> check(DateTime now) async {
    final own = await ownVersion();
    final http.Response response;
    try {
      response = await client
          .get(Uri.parse(url), headers: {'User-Agent': 'Immich2/$own', 'Accept': 'application/vnd.github+json'})
          .timeout(_askTimeout);
    } on Exception {
      throw const Immich2CheckFailed();
    }
    if (response.statusCode == 404) {
      // No release published yet.
      await store.setLastChecked(now);
      return const Immich2UpToDate();
    }
    if (response.statusCode != 200) {
      throw Immich2CheckFailed(response.statusCode);
    }
    final Immich2Release release;
    try {
      release = Immich2Release.fromJson(response.body);
    } on FormatException {
      throw Immich2CheckFailed(response.statusCode);
    }
    await store.setLastChecked(now);
    if (!immich2IsNewer(release.tag, own)) {
      return const Immich2UpToDate();
    }
    return Immich2Newer(release, skipped: await store.skipped() == release.version);
  }

  Future<void> skip(Immich2Release release) => store.setSkipped(release.version);

  /// The release's page, when it is on Immich²'s GitHub (or this test build's mock); null otherwise.
  String? trustedPage(Immich2Release release) => immich2TrustedPage(release.page, updateUrl: url) ? release.page : null;

  /// Downloads the release's APK and checks it. Returns the checked file, ready for [install]; throws
  /// [Immich2NoApk], [Immich2DownloadFailed] or [Immich2Refused], leaving no file behind. Null when cancelled.
  Future<File?> download(
    Immich2Release release, {
    required void Function(int done, int total) onProgress,
    required void Function() onChecking,
    required Immich2Cancel cancel,
  }) async {
    final asset = release.apk;
    if (asset == null || !immich2TrustedDownload(asset.url, updateUrl: url)) {
      throw const Immich2NoApk();
    }
    final dir = await cacheDir();
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
    dir.createSync(recursive: true);
    final file = File('${dir.path}/update.apk');
    try {
      final digest = await _fetch(asset, file, onProgress, cancel);
      if (digest == null) {
        _remove(dir);
        return null;
      }
      onChecking();
      final refusal = immich2CheckApk(
        apk: await installer.inspect(file.path),
        own: await installer.self(),
        sha256: digest,
        publishedSha256: asset.sha256,
      );
      if (refusal != null) {
        throw Immich2Refused(refusal);
      }
      return file;
    } catch (_) {
      _remove(dir);
      rethrow;
    }
  }

  /// Hands the checked APK to Android; see [Immich2Installer.install]. The file is removed once Android has answered.
  Future<String?> install(File file) async {
    try {
      return await installer.install(file.path);
    } finally {
      _remove(file.parent);
    }
  }

  /// Writes the asset to [file], returning its SHA-256 (hex), or null when cancelled.
  Future<String?> _fetch(
    Immich2ReleaseAsset asset,
    File file,
    void Function(int, int) onProgress,
    Immich2Cancel cancel,
  ) async {
    final http.StreamedResponse response;
    try {
      response = await client.send(http.Request('GET', Uri.parse(asset.url))).timeout(_askTimeout);
    } on Exception catch (e) {
      throw Immich2DownloadFailed(_words(e));
    }
    if (response.statusCode != 200) {
      throw Immich2DownloadFailed('HTTP ${response.statusCode}');
    }
    if (cancel.isCancelled) {
      return null;
    }
    final total = response.contentLength ?? asset.size;
    // Never more than the release says the APK is, and never past the cap.
    final limit = asset.size > 0 && asset.size < maxBytes ? asset.size : maxBytes;
    if (total > limit) {
      throw Immich2DownloadFailed('$total bytes, more than $limit');
    }
    final sink = file.openWrite();
    final hashed = _DigestSink();
    final hasher = sha256.startChunkedConversion(hashed);
    var done = 0;
    try {
      final chunks = response.stream.timeout(_stallTimeout).listen(null, cancelOnError: true);
      final finished = Completer<bool>();
      unawaited(cancel._done.future.then((_) => finished.isCompleted ? null : finished.complete(false)));
      chunks
        ..onData((chunk) {
          if (done + chunk.length > limit) {
            if (!finished.isCompleted) {
              finished.completeError(Immich2DownloadFailed('More than $limit bytes'));
            }
            return;
          }
          sink.add(chunk);
          hasher.add(chunk);
          done += chunk.length;
          onProgress(done, total);
        })
        ..onError((Object e) => finished.isCompleted ? null : finished.completeError(e))
        ..onDone(() => finished.isCompleted ? null : finished.complete(true));
      final bool complete;
      try {
        complete = await finished.future;
      } finally {
        await chunks.cancel();
      }
      if (!complete) {
        return null;
      }
    } on Immich2DownloadFailed {
      rethrow;
    } on Exception catch (e) {
      throw Immich2DownloadFailed(_words(e));
    } finally {
      await sink.close();
    }
    hasher.close();
    if (total > 0 && done != total) {
      throw Immich2DownloadFailed('$done of $total bytes');
    }
    return hashed.value.toString();
  }

  static String _words(Exception e) => switch (e) {
    TimeoutException() => 'No answer',
    SocketException(:final message) => message,
    http.ClientException(:final message) => message,
    FileSystemException(:final message) => message,
    _ => e.toString(),
  };

  static void _remove(Directory dir) {
    try {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } on FileSystemException {
      // The cache is cleared again before the next download.
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// The update settings, as rows of upstream's settings table under `immich2Update*` keys (as server_to_phone does).
class Immich2DriftUpdateStore implements Immich2UpdateStore {
  static const lastCheckedKey = 'immich2UpdateLastChecked';
  static const skippedKey = 'immich2UpdateSkipped';
  final Drift _db;

  const Immich2DriftUpdateStore(this._db);

  @override
  Future<DateTime?> lastChecked() async => DateTime.tryParse(await _read(lastCheckedKey) ?? '');

  @override
  Future<void> setLastChecked(DateTime value) => _write(lastCheckedKey, value.toUtc().toIso8601String());

  @override
  Future<String?> skipped() => _read(skippedKey);

  @override
  Future<void> setSkipped(String version) => _write(skippedKey, version);

  Future<String?> _read(String key) async =>
      (await (_db.select(_db.settingsEntity)..where((r) => r.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _write(String key, String value) => _db
      .into(_db.settingsEntity)
      .insertOnConflictUpdate(
        SettingsEntityCompanion.insert(key: key, value: Value(value), updatedAt: Value(DateTime.now())),
      );
}

/// Kotlin's `Immich2Installer` (android/.../immich2/Immich2Installer.kt).
class Immich2ChannelInstaller implements Immich2Installer {
  static const _channel = MethodChannel('immich2/installer');

  const Immich2ChannelInstaller();

  @override
  Future<Immich2ApkIdentity> inspect(String path) async =>
      Immich2ApkIdentity.fromMap(await _channel.invokeMethod<Map<Object?, Object?>>('inspect', {'path': path}) ?? {});

  @override
  Future<Immich2ApkIdentity> self() async =>
      Immich2ApkIdentity.fromMap(await _channel.invokeMethod<Map<Object?, Object?>>('self') ?? {});

  @override
  Future<String?> install(String path) async {
    final answer = await _channel.invokeMethod<Map<Object?, Object?>>('install', {'path': path}) ?? {};
    return switch (answer['status']) {
      'installed' => null,
      'cancelled' => '',
      _ => (answer['message'] as String?) ?? 'Unknown',
    };
  }
}
