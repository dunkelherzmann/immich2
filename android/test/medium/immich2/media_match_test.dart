import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/immich2/utilities/media_match.dart';

ScanItem _item(String id, {bool remote = false, bool video = false, int? duration = 10000, String? hash}) => (
  id: id,
  name: id,
  remote: remote,
  video: video,
  duration: video ? duration : null,
  width: remote ? 640 : 1920,
  height: remote ? 360 : 1080,
  checksum: hash,
  thumb: null,
);

// Synthetic normalized luminance. Each of the 64 cells occupies four pixels.
// Flipping one cell per row challenges the index even with only one common band.
Uint8List _frame({int flipped = 0, int offset = 0, int contrast = 24}) => Uint8List.fromList(
  List.generate(256, (i) {
    final row = i ~/ 32;
    final column = i % 16 ~/ 2;
    final bright = (row + column).isEven != (column == 0 && row < flipped);
    return 128 + offset + (bright ? contrast : -contrast);
  }),
);

void main() {
  late MediaMatches matches;
  setUp(() => matches = MediaMatches());

  test('renamed phone copies need one sample and one witness per extra copy', () {
    final a = _item('original.jpg');
    final b = _item('copy.jpg');
    final c = _item('third.jpeg');
    expect(matches.needsSample(a, 'hash'), isTrue);
    expect(matches.needsSample(b, 'hash'), isFalse);
    expect(matches.needsSample(c, 'hash'), isFalse);
    expect(matches.pairs, [
      (left: a, right: b, evidence: Evidence.identical),
      (left: a, right: c, evidence: Evidence.identical),
    ]);
  });

  test('a readable twin replaces a failed sample and still counts as exact', () {
    final missing = _item('gone.jpg');
    final twin = _item('copy.jpg');
    final resized = _item('small.png');
    expect(matches.needsSample(missing, 'hash'), isTrue);
    matches.sampleFailed('hash');
    expect(matches.needsSample(twin, 'hash'), isTrue);
    matches.index(twin, [_frame()]);
    expect(matches.needsSample(resized, 'other'), isTrue);
    matches.index(resized, [_frame(offset: 2)]);
    expect(matches.needsSample(_item('backup', remote: true), 'hash'), isFalse);
    expect(matches.pairs, [
      (left: missing, right: twin, evidence: Evidence.identical),
      (left: twin, right: resized, evidence: Evidence.photo),
    ]);
  });

  test('a phone file and its server backup count once, including videos', () {
    for (final video in [false, true]) {
      final hash = 'hash-$video';
      expect(matches.needsSample(_item('phone-$video', video: video), hash), isTrue);
      expect(matches.needsSample(_item('backup-$video', remote: true, video: video), hash), isFalse);
    }
    expect(matches.pairs, isEmpty);
  });

  test('missing checksums and repeated names never prove identity', () {
    for (final hash in [null, null, '', '', 'a', 'b']) {
      expect(matches.needsSample(_item('same.jpg'), hash), isTrue);
    }
    expect(matches.pairs, isEmpty);
  });

  test('different sizes and formats can match across seven changed bits', () {
    final a = _item('full.heic', hash: 'a');
    final b = _item('small.jpg', remote: true, hash: 'b');
    expect(matches.needsSample(a, a.checksum), isTrue);
    matches.index(a, [_frame()]);
    expect(matches.needsSample(b, b.checksum), isTrue);
    matches.index(b, [_frame(flipped: 7, offset: 2)]);
    expect(matches.pairs.single, (left: a, right: b, evidence: Evidence.photo));
  });

  test('eight changed bits exceed tolerance even in one shared band', () {
    final changed = _frame();
    // Invert all eight cells of the first row, leaving seven matching bands.
    for (var i = 0; i < 32; i++) {
      changed[i] = 256 - changed[i];
    }
    matches.index(_item('a'), [_frame()]);
    matches.index(_item('b'), [changed]);
    expect(matches.pairs, isEmpty);
  });

  test('brightness distance rejects a matching hash and avoids transitive matches', () {
    matches.index(_item('a'), [_frame()]);
    matches.index(_item('c'), [_frame(offset: 20)]);
    expect(matches.pairs, isEmpty);
    matches.index(_item('b'), [_frame(offset: 10)]);
    expect(matches.pairs.single.right.id, 'b');
  });

  test('flat photos are uninformative even when the previews coincide', () {
    for (final id in ['a', 'b']) {
      matches.index(_item(id), [_frame(contrast: 0)]);
    }
    expect(matches.pairs, isEmpty);
  });

  final a = _frame();
  final b = _frame(offset: 40);
  final c = _frame(offset: 80);
  final clip = _item('clip.mp4', video: true);
  final frames = [a, b, c, a];

  test('two corresponding timeline samples suffice despite a different opening', () {
    final copy = _item('copy.webm', video: true, duration: 10400);
    matches.index(clip, frames);
    matches.index(copy, [c, _frame(offset: 41), b, _frame(offset: 2)]);
    expect(matches.pairs.single, (left: clip, right: copy, evidence: Evidence.frames));
  });

  test('a shared opening and one later hit alone do not match local videos', () {
    matches.index(clip, frames);
    matches.index(_item('different', video: true), [a, b, a, c]);
    expect(matches.pairs, isEmpty);
  });

  test('server poster is weaker evidence and cannot match a still photo', () {
    final server = _item('remote', video: true, remote: true);
    matches.index(_item('photo'), [a]);
    matches.index(clip, frames);
    matches.index(server, [_frame(offset: 1)]);
    expect(matches.pairs.single, (left: clip, right: server, evidence: Evidence.poster));
  });

  test('a different server poster fails despite a later frame hit', () {
    matches.index(clip, frames);
    matches.index(_item('poster', video: true, remote: true), [b]);
    expect(matches.pairs, isEmpty);
  });

  test('video matches require known, compatible durations even for posters', () {
    for (final remote in [false, true]) {
      for (final duration in [null, 0, 10401, 60000]) {
        final index = MediaMatches();
        index.index(clip, frames);
        index.index(_item('other', video: true, remote: remote, duration: duration), remote ? [a] : frames);
        expect(index.pairs, isEmpty, reason: 'remote=$remote duration=$duration');
      }
    }
  });
}
