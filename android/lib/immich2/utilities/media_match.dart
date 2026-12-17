import 'dart:typed_data';

enum Evidence { identical, photo, frames, poster }

typedef ScanItem = ({
  String id,
  String name,
  bool remote,
  bool video,
  int? duration,
  int? width,
  int? height,
  String? checksum,
  String? thumb,
});
typedef MediaPair = ({ScanItem left, ScanItem right, Evidence evidence});

class _Frame {
  final Uint8List pixels;
  int bits = 0;
  bool useful = false;
  _Frame(this.pixels) {
    final mean = pixels.reduce((a, b) => a + b) ~/ 256;
    var contrast = 0;
    for (var y = 0; y < 16; y += 2) {
      for (var x = 0; x < 16; x += 2) {
        final i = y * 16 + x;
        final delta = (pixels[i] + pixels[i + 1] + pixels[i + 16] + pixels[i + 17]) ~/ 4 - mean;
        contrast += delta.abs();
        bits = (bits << 1) | (delta > 0 ? 1 : 0);
      }
    }
    useful = contrast >= 64 * 8;
  }

  bool near(_Frame other) {
    if (!useful || !other.useful) {
      return false;
    }
    var different = bits ^ other.bits;
    for (var i = 0; i < 7 && different != 0; i++) {
      different &= different - 1;
    }
    if (different != 0) {
      return false;
    }
    var error = 0;
    for (var i = 0; i < 256; i++) {
      error += (pixels[i] - other.pixels[i]).abs();
      if (error > 256 * 10) {
        return false;
      }
    }
    return true;
  }
}

class _Print {
  final ScanItem item;
  final List<_Frame> frames;
  _Print(this.item, List<Uint8List> samples) : frames = samples.map(_Frame.new).toList();

  Evidence? compare(_Print other) {
    if (!item.video) {
      return frames.first.near(other.frames.first) ? Evidence.photo : null;
    }
    final a = item.duration ?? 0;
    final b = other.item.duration ?? 0;
    if (a <= 0 || b <= 0 || (a - b).abs() > 200 + 0.02 * (a < b ? a : b)) {
      return null;
    }
    if (item.remote || other.item.remote) {
      return frames.first.near(other.frames.first) ? Evidence.poster : null;
    }
    var hits = 0;
    for (var i = 1; i <= 3; i++) {
      if (frames[i].near(other.frames[i])) {
        hits++;
      }
    }
    return hits >= 2 ? Evidence.frames : null;
  }
}

/// One direct witness per additional copy. Never infer A matches C through B.
/// Process local items first so a backup on the server is just one logical asset.
class MediaMatches {
  final _byHash = <String, ScanItem>{};
  final _bands = <int, List<_Print>>{};
  final pairs = <MediaPair>[];

  // Keep the exact witness even if its preview failed. Allow one more
  // sampling attempt for each later copy until a decode succeeds.
  final _retry = <String>{};

  void sampleFailed(String? checksum) {
    if (checksum != null && checksum.isNotEmpty) {
      _retry.add(checksum);
    }
  }

  bool needsSample(ScanItem item, String? checksum) {
    if (checksum == null || checksum.isEmpty) {
      return true;
    }
    final prior = _byHash[checksum];
    if (prior == null) {
      _byHash[checksum] = item;
      return true;
    }
    if (prior.remote == item.remote) {
      pairs.add((left: prior, right: item, evidence: Evidence.identical));
    }
    return _retry.remove(checksum);
  }

  void index(ScanItem item, List<Uint8List> samples) {
    final current = _Print(item, samples);
    // At most seven changed bits leave at least one of eight bytes unchanged.
    final seen = <_Print>{};
    var found = false;
    for (var i = 0; i < current.frames.length; i++) {
      final frame = current.frames[i];
      if (!frame.useful) {
        continue;
      }
      for (var j = 0; j < 8; j++) {
        final key = (((item.video ? i + 1 : 0) * 8 + j) << 8) | ((frame.bits >>> (8 * j)) & 255);
        final bucket = _bands.putIfAbsent(key, () => []);
        if (!found) {
          for (final prior in bucket.reversed) {
            if (!seen.add(prior)) {
              continue;
            }
            final evidence = current.compare(prior);
            if (evidence != null) {
              pairs.add((left: prior.item, right: item, evidence: evidence));
              found = true;
              break;
            }
          }
        }
        bucket.add(current);
      }
    }
  }
}
