// Immich²: updating itself (SPECIFICATION.md, "Updating itself"), against a stubbed GitHub answer and a stubbed
// Android installer: the version compare, the choice of the APK, the check and the refusals.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:immich_mobile/immich2/update/release.dart';
import 'package:immich_mobile/immich2/update/update.service.dart';

const _ours = 'b6bc6a7e71b43e12b3f461a61b675b4426d9ab05b3a255732c574b3f80c14556';
const _theirs = '0000000000000000000000000000000000000000000000000000000000000001';
final _apkBytes = utf8.encode('PK not really an apk, the installer is stubbed');
final _apkSha = sha256.convert(_apkBytes).toString();

const _downloads = 'https://github.com/dunkelherzmann/immich2/releases/download';

String _releaseJson({
  String tag = 'v3.4.4-immich2',
  List<Map<String, Object?>>? assets,
  String? apkUrl,
  int? apkSize,
  String body = '## What\'s new\n\n- Updates itself\n* From GitHub\nPlain line',
}) => jsonEncode({
  'tag_name': tag,
  'html_url': 'https://github.com/dunkelherzmann/immich2/releases/tag/$tag',
  'body': body,
  'assets':
      assets ??
      [
        {
          'name': 'Immich2-3.4.4-dnklhrzmnn.apk',
          'browser_download_url': apkUrl ?? '$_downloads/v3.4.4-immich2/Immich2-3.4.4.apk',
          'size': apkSize ?? _apkBytes.length,
          'digest': 'sha256:$_apkSha',
        },
        {'name': 'SHA256SUMS.txt', 'browser_download_url': '$_downloads/v3.4.4-immich2/SHA256SUMS.txt', 'size': 95},
      ],
});

class _Store implements Immich2UpdateStore {
  DateTime? last;
  String? skippedVersion;
  @override
  Future<DateTime?> lastChecked() async => last;
  @override
  Future<void> setLastChecked(DateTime value) async => last = value;
  @override
  Future<String?> skipped() async => skippedVersion;
  @override
  Future<void> setSkipped(String version) async => skippedVersion = version;
}

class _Installer implements Immich2Installer {
  Immich2ApkIdentity apk = const Immich2ApkIdentity(kImmich2Package, [_ours]);
  Immich2ApkIdentity own = const Immich2ApkIdentity(kImmich2Package, [_ours]);
  final installed = <String>[];
  @override
  Future<Immich2ApkIdentity> inspect(String path) async => apk;
  @override
  Future<Immich2ApkIdentity> self() async => own;
  @override
  Future<String?> install(String path) async {
    installed.add(path);
    return null;
  }
}

void main() {
  group('version compare', () {
    test('a higher upstream version or release number is newer', () {
      expect(immich2IsNewer('v3.4.4-immich2', '3.4.3-immich2'), isTrue);
      expect(immich2IsNewer('v3.5.0-immich2', '3.4.9-immich2.7'), isTrue);
      expect(immich2IsNewer('v4.0.0-immich2', '3.4.3-immich2'), isTrue);
      expect(immich2IsNewer('v3.4.3-immich2.1', '3.4.3-immich2'), isTrue);
      expect(immich2IsNewer('v3.4.3-immich2.10', '3.4.3-immich2.9'), isTrue);
    });

    test('the same, an older one or a tag that is not ours is not newer', () {
      expect(immich2IsNewer('v3.4.3-immich2', '3.4.3-immich2'), isFalse);
      expect(immich2IsNewer('v3.4.3-immich2.2', '3.4.3-immich2.2'), isFalse);
      expect(immich2IsNewer('v3.4.2-immich2.2', '3.4.3-immich2'), isFalse);
      expect(immich2IsNewer('v3.4.3-immich2', '3.4.3-immich2.1'), isFalse);
      expect(immich2IsNewer('v4.0.0', '3.4.3-immich2'), isFalse, reason: "upstream's tag");
      expect(immich2IsNewer('v4.0.0-rc.1', '3.4.3-immich2'), isFalse);
      expect(immich2IsNewer('nightly', '3.4.3-immich2'), isFalse);
      expect(immich2IsNewer('v3.4.4-immich2', 'unknown'), isFalse);
    });

    test("a debug build compares by its upstream version", () {
      expect(immich2IsNewer('v3.4.4-immich2', '3.4.3-DEBUG'), isTrue);
      expect(immich2IsNewer('v3.4.3-immich2', '3.4.3-DEBUG'), isFalse);
    });

    test('the check at start is due once a day', () {
      final now = DateTime(2026, 12, 17, 12);
      expect(immich2CheckDue(null, now), isTrue);
      expect(immich2CheckDue(now.subtract(const Duration(hours: 23)), now), isFalse);
      expect(immich2CheckDue(now.subtract(const Duration(days: 1)), now), isTrue);
      expect(immich2CheckDue(now.add(const Duration(hours: 1)), now), isTrue, reason: 'the clock went back');
    });
  });

  group('the release', () {
    test("reads GitHub's answer: version, notes, page and the APK's SHA-256", () {
      final r = Immich2Release.fromJson(_releaseJson());
      expect(r.version, '3.4.4-immich2');
      expect(r.noteLines, ['• Updates itself', '• From GitHub', 'Plain line']);
      expect(r.page, endsWith('/tag/v3.4.4-immich2'));
      expect(r.apk?.name, 'Immich2-3.4.4-dnklhrzmnn.apk');
      expect(r.apk?.sha256, _apkSha);
    });

    test('the APK is the one .apk asset; none or several give none', () {
      Immich2ReleaseAsset? apk(List<String> names) => Immich2Release.fromJson(
        _releaseJson(
          assets: [
            for (final n in names) {'name': n, 'browser_download_url': 'https://e.test/$n'},
          ],
        ),
      ).apk;
      expect(apk(['a.APK', 'SHA256SUMS.txt'])?.name, 'a.APK');
      expect(apk(['SHA256SUMS.txt']), isNull);
      expect(apk(['arm64.apk', 'x86.apk']), isNull);
    });

    test('an answer without a version is refused', () {
      expect(() => Immich2Release.fromJson('{"message":"Not Found"}'), throwsFormatException);
      expect(() => Immich2Release.fromJson('[]'), throwsFormatException);
    });
  });

  group('where an update may come from', () {
    test("the APK only from Immich²'s GitHub release downloads", () {
      expect(immich2TrustedDownload('$_downloads/v4.0.0-immich2/Immich2.apk'), isTrue);
      for (final url in [
        'https://example.test/Immich2.apk',
        'http://github.com/dunkelherzmann/immich2/releases/download/v4.0.0-immich2/Immich2.apk',
        'https://github.com/someone/immich2/releases/download/v4.0.0-immich2/Immich2.apk',
        'https://github.com/dunkelherzmann/immich2/releases/download/../../../someone/x/releases/download/a.apk',
        'https://user@github.com/dunkelherzmann/immich2/releases/download/v4.0.0-immich2/Immich2.apk',
        'https://github.com.evil.test/dunkelherzmann/immich2/releases/download/v4.0.0-immich2/Immich2.apk',
        'https://github.com:8443/dunkelherzmann/immich2/releases/download/v4.0.0-immich2/Immich2.apk',
        'not a url',
      ]) {
        expect(immich2TrustedDownload(url), isFalse, reason: url);
      }
    });

    test("the release page only on Immich²'s GitHub", () {
      expect(immich2TrustedPage('https://github.com/dunkelherzmann/immich2/releases/tag/v4.0.0-immich2'), isTrue);
      for (final url in [
        'https://evil.test/dunkelherzmann/immich2/',
        'http://github.com/dunkelherzmann/immich2/releases',
        'https://github.com/dunkelherzmann/immich2-fake/releases',
        'intent://github.com/dunkelherzmann/immich2/#Intent;end',
        'javascript:alert(1)',
        '',
      ]) {
        expect(immich2TrustedPage(url), isFalse, reason: url);
      }
    });

    test("a test build pointed at a mock trusts only the mock's address", () {
      const mock = 'http://127.0.0.1:8786/repos/dunkelherzmann/immich2/releases/latest';
      expect(immich2TrustedDownload('http://127.0.0.1:8786/download/new.apk', updateUrl: mock), isTrue);
      expect(immich2TrustedPage('http://127.0.0.1:8786/release/v3.4.3-immich2.1', updateUrl: mock), isTrue);
      expect(immich2TrustedDownload('http://127.0.0.1:9999/download/new.apk', updateUrl: mock), isFalse);
      expect(immich2TrustedDownload('$_downloads/v4.0.0-immich2/Immich2.apk', updateUrl: mock), isFalse);
    });
  });

  group('the APK checks', () {
    const own = Immich2ApkIdentity(kImmich2Package, [_ours]);
    Immich2Refusal? check(Immich2ApkIdentity apk, {Immich2ApkIdentity mine = own, String? published = 'aa'}) =>
        immich2CheckApk(apk: apk, own: mine, sha256: 'AA', publishedSha256: published);

    test('our package with our certificate passes', () {
      expect(check(const Immich2ApkIdentity(kImmich2Package, [_ours])), isNull);
      expect(check(const Immich2ApkIdentity(kImmich2Package, [_ours]), published: null), isNull);
    });

    test('a SHA-256 other than the published one is refused', () {
      expect(immich2CheckApk(apk: own, own: own, sha256: 'ab', publishedSha256: 'aa'), isA<Immich2Mismatch>());
    });

    test('another package is refused, and so is our release in a debug build', () {
      expect(
        check(const Immich2ApkIdentity('app.alextran.immich', [_ours])),
        isA<Immich2WrongPackage>().having((r) => r.package, 'package', 'app.alextran.immich'),
      );
      expect(check(const Immich2ApkIdentity('', [])), isA<Immich2WrongPackage>(), reason: 'unreadable APK');
      expect(check(own, mine: const Immich2ApkIdentity('$kImmich2Package.debug', [_ours])), isA<Immich2WrongPackage>());
    });

    test('another certificate, an extra one or none is refused', () {
      expect(check(const Immich2ApkIdentity(kImmich2Package, [_theirs])), isA<Immich2WrongSigner>());
      expect(check(const Immich2ApkIdentity(kImmich2Package, [_ours, _theirs])), isA<Immich2WrongSigner>());
      expect(check(const Immich2ApkIdentity(kImmich2Package, [])), isA<Immich2WrongSigner>());
      expect(
        check(const Immich2ApkIdentity(kImmich2Package, [_ours]), mine: const Immich2ApkIdentity(kImmich2Package, [])),
        isA<Immich2WrongSigner>(),
      );
    });
  });

  group('the service against a stubbed GitHub', () {
    late Directory tmp;
    late _Store store;
    late _Installer installer;
    final now = DateTime.utc(2026, 12, 17, 12);
    final asked = <http.BaseRequest>[];

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('immich2-update-test');
      store = _Store();
      installer = _Installer();
      asked.clear();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Immich2UpdateService service(
      Future<http.Response> Function(http.Request) answer, {
      String own = '3.4.3-immich2',
      int maxBytes = kImmich2MaxApkBytes,
    }) => Immich2UpdateService(
      client: MockClient((request) {
        asked.add(request);
        return answer(request);
      }),
      store: store,
      installer: installer,
      ownVersion: () async => own,
      cacheDir: () async => Directory('${tmp.path}/immich2-update'),
      url: kImmich2LatestReleaseUrl,
      maxBytes: maxBytes,
    );

    Future<http.Response> github(http.Request r, {String json = '', int status = 200, List<int>? apk}) async =>
        r.url.toString() == kImmich2LatestReleaseUrl
        ? http.Response(json.isEmpty ? _releaseJson() : json, status)
        : http.Response.bytes(apk ?? _apkBytes, 200);

    test('finds a newer release, asking only the API with a User-Agent', () async {
      final found = await service((r) => github(r)).check(now);
      expect(found, isA<Immich2Newer>().having((f) => f.release.version, 'version', '3.4.4-immich2'));
      expect((found as Immich2Newer).skipped, isFalse);
      expect(asked.single.method, 'GET');
      expect(asked.single.headers['User-Agent'], 'Immich2/3.4.3-immich2');
      expect(store.last, now);
    });

    test('the same version, no release yet (404) or a tag not ours is up to date', () async {
      expect(await service((r) => github(r), own: '3.4.4-immich2').check(now), isA<Immich2UpToDate>());
      expect(await service((r) => github(r, status: 404, json: '{}')).check(now), isA<Immich2UpToDate>());
      expect(await service((r) => github(r, json: _releaseJson(tag: 'v4.0.0'))).check(now), isA<Immich2UpToDate>());
    });

    test('a skipped version is marked, a later one is not', () async {
      store.skippedVersion = '3.4.4-immich2';
      expect(((await service((r) => github(r)).check(now)) as Immich2Newer).skipped, isTrue);
      final later = await service((r) => github(r, json: _releaseJson(tag: 'v3.4.5-immich2'))).check(now);
      expect((later as Immich2Newer).skipped, isFalse);
    });

    test('an error or no answer fails the check and leaves the time unchanged', () async {
      await expectLater(
        service((r) => github(r, status: 403, json: '{}')).check(now),
        throwsA(isA<Immich2CheckFailed>().having((e) => e.status, 'status', 403)),
      );
      await expectLater(
        service((r) => throw const SocketException('offline')).check(now),
        throwsA(isA<Immich2CheckFailed>().having((e) => e.status, 'status', null)),
      );
      expect(store.last, isNull);
    });

    test('downloads, checks and installs our APK', () async {
      final s = service((r) => github(r));
      final release = ((await s.check(now)) as Immich2Newer).release;
      final progress = <int>[];
      var checking = false;
      final file = await s.download(
        release,
        onProgress: (done, total) => progress.add(done),
        onChecking: () => checking = true,
        cancel: Immich2Cancel(),
      );
      expect(file, isNotNull);
      expect(file!.readAsBytesSync(), _apkBytes);
      expect(progress.last, _apkBytes.length);
      expect(checking, isTrue);
      expect(await s.install(file), isNull);
      expect(installer.installed, [file.path]);
      expect(file.existsSync(), isFalse, reason: 'removed once Android answered');
    });

    Future<Object?> downloadOutcome(Immich2UpdateService s, {String? json}) async {
      final release = Immich2Release.fromJson(json ?? _releaseJson());
      try {
        return await s.download(release, onProgress: (_, _) {}, onChecking: () {}, cancel: Immich2Cancel());
      } catch (e) {
        return e;
      }
    }

    void expectNothingLeft() => expect(Directory('${tmp.path}/immich2-update').existsSync(), isFalse);

    test('refuses a file whose SHA-256 differs from the published one, and deletes it', () async {
      // The published size, other bytes: only the SHA-256 tells.
      final other = [..._apkBytes.sublist(0, _apkBytes.length - 1), 0];
      final outcome = await downloadOutcome(service((r) => github(r, apk: other)));
      expect(outcome, isA<Immich2Refused>().having((e) => e.refusal, 'refusal', isA<Immich2Mismatch>()));
      expectNothingLeft();
      expect(installer.installed, isEmpty);
    });

    test('refuses another package, and deletes it', () async {
      installer.apk = const Immich2ApkIdentity('com.example.other', [_ours]);
      final outcome = await downloadOutcome(service((r) => github(r)));
      expect(outcome, isA<Immich2Refused>().having((e) => e.refusal, 'refusal', isA<Immich2WrongPackage>()));
      expectNothingLeft();
    });

    test('refuses another signing certificate, and deletes it', () async {
      installer.apk = const Immich2ApkIdentity(kImmich2Package, [_theirs]);
      final outcome = await downloadOutcome(service((r) => github(r)));
      expect(outcome, isA<Immich2Refused>().having((e) => e.refusal, 'refusal', isA<Immich2WrongSigner>()));
      expectNothingLeft();
      expect(installer.installed, isEmpty);
    });

    test('a release without one APK downloads nothing', () async {
      final json = _releaseJson(
        assets: [
          {'name': 'SHA256SUMS.txt', 'browser_download_url': 'https://e.test/s'},
        ],
      );
      expect(await downloadOutcome(service((r) => github(r)), json: json), isA<Immich2NoApk>());
      expect(asked, isEmpty);
    });

    test('an APK somewhere other than our GitHub releases is not downloaded', () async {
      final outcome = await downloadOutcome(
        service((r) => github(r)),
        json: _releaseJson(apkUrl: 'https://example.test/Immich2-3.4.4.apk'),
      );
      expect(outcome, isA<Immich2NoApk>());
      expect(asked, isEmpty);
    });

    test('the page of a release elsewhere is not offered', () async {
      final s = service((r) => github(r));
      expect(s.trustedPage(Immich2Release.fromJson(_releaseJson())), startsWith('https://github.com/dunkelherzmann/'));
      final elsewhere = jsonDecode(_releaseJson()) as Map<String, dynamic>..['html_url'] = 'https://evil.test/';
      expect(s.trustedPage(Immich2Release.fromJson(jsonEncode(elsewhere))), isNull);
    });

    test('a download stops past the published size and leaves nothing', () async {
      final outcome = await downloadOutcome(
        service((r) => github(r, apk: [..._apkBytes, ..._apkBytes])),
        json: _releaseJson(apkSize: _apkBytes.length),
      );
      expect(outcome, isA<Immich2DownloadFailed>());
      expectNothingLeft();
      expect(installer.installed, isEmpty);
    });

    test('a download that names no length stops once it passes the published size', () async {
      final s = Immich2UpdateService(
        client: MockClient.streaming((request, _) async {
          asked.add(request);
          return http.StreamedResponse(Stream.fromIterable([_apkBytes, _apkBytes]), 200);
        }),
        store: store,
        installer: installer,
        ownVersion: () async => '3.4.3-immich2',
        cacheDir: () async => Directory('${tmp.path}/immich2-update'),
        url: kImmich2LatestReleaseUrl,
      );
      final outcome = await downloadOutcome(s);
      expect(outcome, isA<Immich2DownloadFailed>().having((e) => e.reason, 'reason', startsWith('More than')));
      expectNothingLeft();
      expect(installer.installed, isEmpty);
    });

    test('a download with no published size stops past the cap', () async {
      expect(kImmich2MaxApkBytes, 300 * 1024 * 1024);
      final s = service((r) => github(r, apk: [..._apkBytes, 0]), maxBytes: _apkBytes.length);
      final outcome = await downloadOutcome(s, json: _releaseJson(apkSize: 0));
      expect(outcome, isA<Immich2DownloadFailed>());
      expectNothingLeft();
    });

    test('a failed download says why and leaves nothing', () async {
      final outcome = await downloadOutcome(service((r) async => http.Response('gone', 404)));
      expect(outcome, isA<Immich2DownloadFailed>().having((e) => e.reason, 'reason', 'HTTP 404'));
      expectNothingLeft();
    });

    test('a cancelled download returns nothing and leaves nothing', () async {
      final cancel = Immich2Cancel()..cancel();
      final s = service((r) => github(r));
      final file = await s.download(
        Immich2Release.fromJson(_releaseJson()),
        onProgress: (_, _) {},
        onChecking: () {},
        cancel: cancel,
      );
      expect(file, isNull);
      expectNothingLeft();
    });
  });
}
