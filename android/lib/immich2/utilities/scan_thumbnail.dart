import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:openapi/api.dart' show ApiClient;

const _maxBytes = 8 * 1024 * 1024;

/// Use Immich's authenticated native client but skip the generated API's
/// Response.fromStream, which buffers the entire body before returning.
Future<Uint8List> scanThumbnail(ApiClient api, String id, Future<void> abort) async {
  final uri = Uri.parse('${api.basePath}/assets/${Uri.encodeComponent(id)}/thumbnail?edited=false&size=thumbnail');
  final request = http.AbortableRequest('GET', uri, abortTrigger: abort)..headers.addAll(api.defaultHeaderMap);
  final response = await api.client.send(request);
  if (response.statusCode != 200 || (response.contentLength ?? 0) > _maxBytes) {
    await response.stream.listen(null, onError: (Object _) {}).cancel();
    throw const FormatException('Unavailable or oversized thumbnail');
  }
  final data = BytesBuilder(copy: false);
  await for (final chunk in response.stream) {
    if (chunk.length > _maxBytes - data.length) {
      throw const FormatException('Oversized thumbnail');
    }
    data.add(chunk);
  }
  if (data.isEmpty) {
    throw const FormatException('Empty thumbnail');
  }
  return data.takeBytes();
}
