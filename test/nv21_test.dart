// RGBA -> NV21 (route A): BT.601 limited-range values asserted on
// synthetic pixels whose conversions are known exactly.
import 'dart:typed_data';

import 'package:dizzy_today/nv21.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List rgbaOf(List<List<int>> rows) {
  final h = rows.length, w = rows.first.length ~/ 4;
  final out = Uint8List(w * h * 4);
  var i = 0;
  for (final row in rows) {
    for (final v in row) {
      out[i++] = v;
    }
  }
  return out;
}

void main() {
  group('nv21FromRgba', () {
    test('black 2x2: Y=16, V=U=128', () {
      final img = rgbaOf([
        [0, 0, 0, 255, 0, 0, 0, 255],
        [0, 0, 0, 255, 0, 0, 0, 255],
      ]);
      final r = nv21FromRgba(img, 2, 2);
      expect(r.width, 2);
      expect(r.height, 2);
      expect(r.bytes.length, 2 * 2 * 3 ~/ 2);
      expect(r.bytes.sublist(0, 4), [16, 16, 16, 16]);
      expect(r.bytes[4], 128); // V
      expect(r.bytes[5], 128); // U
    });

    test('white 2x2: Y=235, neutral chroma', () {
      final img = rgbaOf([
        [255, 255, 255, 255, 255, 255, 255, 255],
        [255, 255, 255, 255, 255, 255, 255, 255],
      ]);
      final r = nv21FromRgba(img, 2, 2);
      expect(r.bytes.sublist(0, 4), [235, 235, 235, 235]);
      expect(r.bytes[4], 128);
      expect(r.bytes[5], 128);
    });

    test('pure red 2x2: Y=82, V=240, U=90 (NV21 order V then U)', () {
      final img = rgbaOf([
        [255, 0, 0, 255, 255, 0, 0, 255],
        [255, 0, 0, 255, 255, 0, 0, 255],
      ]);
      final r = nv21FromRgba(img, 2, 2);
      expect(r.bytes.sublist(0, 4), [82, 82, 82, 82]);
      expect(r.bytes[4], 240);
      expect(r.bytes[5], 90);
    });

    test('chroma comes from the 2x2 block average (red+blue mix)', () {
      // Block average RGB = (127, 0, 127) -> U=165, V=175.
      final img = rgbaOf([
        [255, 0, 0, 255, 0, 0, 255, 255],
        [255, 0, 0, 255, 0, 0, 255, 255],
      ]);
      final r = nv21FromRgba(img, 2, 2);
      expect(r.bytes[4], 175); // V
      expect(r.bytes[5], 165); // U
    });

    test('odd dimensions are cropped to even', () {
      final img = Uint8List(3 * 3 * 4); // all black
      final r = nv21FromRgba(img, 3, 3);
      expect(r.width, 2);
      expect(r.height, 2);
      expect(r.bytes.length, 6);
    });

    test('too-small or truncated input yields empty output', () {
      expect(nv21FromRgba(Uint8List(4), 1, 1).bytes, isEmpty);
      expect(nv21FromRgba(Uint8List(8), 4, 4).bytes, isEmpty);
    });

    test('alpha channel is ignored', () {
      final img = rgbaOf([
        [255, 0, 0, 0, 255, 0, 0, 128],
        [255, 0, 0, 64, 255, 0, 0, 255],
      ]);
      final r = nv21FromRgba(img, 2, 2);
      expect(r.bytes.sublist(0, 4), [82, 82, 82, 82]);
    });
  });
}
