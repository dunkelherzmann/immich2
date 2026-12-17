import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:immich_mobile/immich2/utilities/scan_thumbnail.dart';
import 'package:openapi/api.dart' show ApiClient;

class _Client extends http.BaseClient {
  final List<http.StreamedResponse> responses = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    expect(request.url.toString(), 'https://test.invalid/api/assets/photo/thumbnail?edited=false&size=thumbnail');
    expect(request.headers['deviceModel'], 'test');
    expect(request, isA<http.AbortableRequest>());
    return responses.removeAt(0);
  }
}

void main() {
  const limit = 8 * 1024 * 1024;
  final client = _Client();
  final api = ApiClient(basePath: 'https://test.invalid/api')
    ..client = client
    ..addDefaultHeader('deviceModel', 'test');

  Future<Uint8List> fetch() => scanThumbnail(api, 'photo', Completer<void>().future);

  for (final status in [200, 500]) {
    test('cancel before buffering a rejected response ($status)', () async {
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () {
          cancelled = true;
        },
      );
      client.responses.add(http.StreamedResponse(body.stream, status, contentLength: status == 200 ? limit + 1 : null));
      await expectLater(fetch(), throwsFormatException);
      expect(cancelled, isTrue);
      await body.close();
    });
  }

  test('stop at first overflowing chunk and continue with the next thumbnail', () async {
    var readPastLimit = false;
    Stream<List<int>> chunks() async* {
      yield Uint8List(limit);
      yield [1];
      readPastLimit = true;
    }

    client.responses.addAll([
      http.StreamedResponse(chunks(), 200),
      http.StreamedResponse(const Stream.empty(), 200),
      http.StreamedResponse(Stream.value([2, 3]), 200),
    ]);
    await expectLater(fetch(), throwsFormatException);
    expect(readPastLimit, isFalse);
    await expectLater(fetch(), throwsFormatException);
    expect(await fetch(), [2, 3]);
  });
}
