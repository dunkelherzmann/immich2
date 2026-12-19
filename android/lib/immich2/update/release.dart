// Immich²: updating itself from GitHub Releases (SPECIFICATION.md, "Updating itself"). The pure parts: the version
// compare, the API's answer, the choice of the APK and the checks a downloaded APK must pass. No I/O here.
import 'dart:convert';

/// The newest release that is neither a draft nor a prerelease.
const kImmich2LatestReleaseUrl = 'https://api.github.com/repos/dunkelherzmann/immich2/releases/latest';

/// The only package an update may carry: this app's release build.
const kImmich2Package = 'com.dnklhrzmnn.immich2';

/// Where a real build's APKs come from: Immich²'s own GitHub release downloads.
const kImmich2DownloadPrefix = 'https://github.com/dunkelherzmann/immich2/releases/download/';

/// Where a real build's release pages are: Immich²'s GitHub repository.
const kImmich2PagePrefix = 'https://github.com/dunkelherzmann/immich2/';

/// The most an APK download may bring when the release names no size (the release APK is about 110 MB).
const kImmich2MaxApkBytes = 300 * 1024 * 1024;

/// Whether an APK at [url] may be downloaded: only from Immich²'s GitHub releases, or for a test build whose
/// [updateUrl] points at a mock, only from the mock's own `/download/`.
bool immich2TrustedDownload(String url, {String updateUrl = kImmich2LatestReleaseUrl}) =>
    _under(url, updateUrl == kImmich2LatestReleaseUrl ? kImmich2DownloadPrefix : _beside(updateUrl, '/download/'));

/// Whether a release page at [url] may be opened: only on Immich²'s GitHub, or the test build's mock.
bool immich2TrustedPage(String url, {String updateUrl = kImmich2LatestReleaseUrl}) =>
    _under(url, updateUrl == kImmich2LatestReleaseUrl ? kImmich2PagePrefix : _beside(updateUrl, '/'));

String? _beside(String updateUrl, String path) {
  final u = Uri.tryParse(updateUrl);
  return u == null || !u.hasAuthority ? null : '${u.scheme}://${u.authority}$path';
}

/// [url] is at or below [prefix]: same scheme, host and port, no user part, no `..` and a path that starts with the
/// prefix's.
bool _under(String url, String? prefix) {
  final u = Uri.tryParse(url);
  final p = prefix == null ? null : Uri.tryParse(prefix);
  if (u == null || p == null || !u.hasAuthority || url.contains('..') || url.contains('\\')) {
    return false;
  }
  return u.scheme == p.scheme &&
      u.userInfo.isEmpty &&
      u.host == p.host &&
      u.port == p.port &&
      u.path.startsWith(p.path);
}

/// How often the check at start runs.
const kImmich2CheckEvery = Duration(days: 1);

final _version = RegExp(r'^[vV]?(\d+)\.(\d+)\.(\d+)-immich2(?:\.(\d+))?$');
final _ownVersion = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-immich2(?:\.(\d+))?)?(?:-.*)?$');

/// A release tag's numbers: `v3.4.3-immich2.2` → 3, 4, 3, 2 (no release number counts as 0). Null for a tag that
/// isn't an Immich² release, such as upstream's `v3.4.3`.
List<int>? immich2TagNumbers(String tag) => _numbers(_version.firstMatch(tag.trim()));

/// This app's own version's numbers: `3.4.3-immich2.2`, `3.4.3-immich2`, or a debug build's `3.4.3-DEBUG` (0).
List<int>? immich2OwnNumbers(String version) => _numbers(_ownVersion.firstMatch(version.trim()));

List<int>? _numbers(RegExpMatch? m) => m == null ? null : [for (var i = 1; i <= 4; i++) int.parse(m.group(i) ?? '0')];

/// Whether [tag] names a higher version than this app's [own]. Anything that isn't a version counts as not newer.
bool immich2IsNewer(String tag, String own) {
  final newer = immich2TagNumbers(tag);
  final have = immich2OwnNumbers(own);
  if (newer == null || have == null) {
    return false;
  }
  for (var i = 0; i < newer.length; i++) {
    if (newer[i] != have[i]) {
      return newer[i] > have[i];
    }
  }
  return false;
}

/// The version a tag names, as the app shows it: `v3.4.4-immich2` → `3.4.4-immich2`.
String immich2TagVersion(String tag) => tag.trim().replaceFirst(RegExp('^[vV]'), '');

/// Whether the check at start is due: a day since the last answer (or the clock went back).
bool immich2CheckDue(DateTime? lastChecked, DateTime now) =>
    lastChecked == null || now.isBefore(lastChecked) || now.difference(lastChecked) >= kImmich2CheckEvery;

class Immich2ReleaseAsset {
  final String name;
  final String url;
  final int size;

  /// The SHA-256 GitHub computed at upload (lowercase hex); null when it publishes none.
  final String? sha256;

  const Immich2ReleaseAsset({required this.name, required this.url, required this.size, this.sha256});
}

class Immich2Release {
  final String tag;
  final String notes;
  final String page;
  final List<Immich2ReleaseAsset> assets;

  const Immich2Release({required this.tag, required this.notes, required this.page, required this.assets});

  String get version => immich2TagVersion(tag);

  /// The notes as lines to show: list marks as bullets, headings and blank lines left out.
  List<String> get noteLines => [
    for (final raw in const LineSplitter().convert(notes))
      if (raw.trim().isNotEmpty && !raw.trim().startsWith('#'))
        switch (raw.trim()) {
          final l when l.startsWith('- ') || l.startsWith('* ') => '• ${l.substring(2)}',
          final l => l,
        },
  ];

  /// Reads GitHub's answer for one release; throws [FormatException] when it isn't one.
  factory Immich2Release.fromJson(String body) {
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic> || json['tag_name'] is! String) {
      throw const FormatException('GitHub\'s answer names no version');
    }
    final assets = <Immich2ReleaseAsset>[];
    for (final a in (json['assets'] as List?) ?? const []) {
      if (a is! Map<String, dynamic> || a['name'] is! String || a['browser_download_url'] is! String) {
        continue;
      }
      final digest = a['digest'];
      final sha = digest is String && digest.startsWith('sha256:') ? digest.substring(7).toLowerCase() : null;
      assets.add(
        Immich2ReleaseAsset(
          name: a['name'] as String,
          url: a['browser_download_url'] as String,
          size: (a['size'] as num?)?.toInt() ?? 0,
          sha256: sha != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null,
        ),
      );
    }
    return Immich2Release(
      tag: json['tag_name'] as String,
      notes: (json['body'] as String?) ?? '',
      page: (json['html_url'] as String?) ?? '',
      assets: assets,
    );
  }

  /// The release's APK: the one `.apk` asset, or null when it has none or several (nothing is downloaded then).
  Immich2ReleaseAsset? get apk {
    final apks = assets.where((a) => a.name.toLowerCase().endsWith('.apk')).toList();
    return apks.length == 1 ? apks.single : null;
  }
}

/// What Android reads from an APK, or from the running app: its package and its signers' certificates (SHA-256 hex).
class Immich2ApkIdentity {
  final String package;
  final List<String> certificates;

  const Immich2ApkIdentity(this.package, this.certificates);

  factory Immich2ApkIdentity.fromMap(Map<Object?, Object?> map) => Immich2ApkIdentity(
    (map['package'] as String?) ?? '',
    [for (final c in (map['certificates'] as List?) ?? const []) (c as String).toLowerCase()],
  );
}

/// Why a downloaded APK isn't installed.
sealed class Immich2Refusal {
  const Immich2Refusal();
}

/// Its SHA-256 isn't the one GitHub publishes.
class Immich2Mismatch extends Immich2Refusal {
  const Immich2Mismatch();
}

/// It is another app (or this one's debug build): [package].
class Immich2WrongPackage extends Immich2Refusal {
  final String package;
  const Immich2WrongPackage(this.package);
}

/// It isn't signed with the running app's key.
class Immich2WrongSigner extends Immich2Refusal {
  const Immich2WrongSigner();
}

/// The checks a downloaded APK must pass before Android's installer sees it: the SHA-256 GitHub publishes (when it
/// publishes one), the package (Immich²'s, and the running app's), and the very same signing certificates as the
/// running app. Null when it may be installed.
Immich2Refusal? immich2CheckApk({
  required Immich2ApkIdentity apk,
  required Immich2ApkIdentity own,
  required String sha256,
  required String? publishedSha256,
}) {
  if (publishedSha256 != null && sha256.toLowerCase() != publishedSha256.toLowerCase()) {
    return const Immich2Mismatch();
  }
  if (apk.package != kImmich2Package || apk.package != own.package) {
    return Immich2WrongPackage(apk.package);
  }
  final mine = own.certificates.toSet();
  final theirs = apk.certificates.toSet();
  if (theirs.isEmpty || mine.isEmpty || theirs.length != mine.length || !theirs.containsAll(mine)) {
    return const Immich2WrongSigner();
  }
  return null;
}
