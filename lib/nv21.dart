// Shared YUV420 -> NV21 conversion (Android camera frames).
//
// This existed in three identical copies (RecordPage QC, iris
// recorder, iris measurement page) until the 2026-11-12 audit
// flagged the drift risk: the 2026-11-11 "eyes not found" rotation
// fix landed in exactly one of the consumers. One implementation,
// three call sites.

import 'dart:typed_data';

import 'package:camera/camera.dart';

/// Standard YUV420 -> NV21 conversion (Android camera frames).
Uint8List nv21FromYuv420(CameraImage img) {
  final w = img.width, h = img.height;
  final yPlane = img.planes[0];
  final uPlane = img.planes[1];
  final vPlane = img.planes[2];
  final out = Uint8List(w * h * 3 ~/ 2);
  int idx = 0;
  for (int r = 0; r < h; r++) {
    for (int c = 0; c < w; c++) {
      out[idx++] = yPlane.bytes[r * yPlane.bytesPerRow + c];
    }
  }
  final uvH = h ~/ 2, uvW = w ~/ 2;
  for (int r = 0; r < uvH; r++) {
    for (int c = 0; c < uvW; c++) {
      final v = vPlane.bytes[r * vPlane.bytesPerRow + c * (vPlane.bytesPerPixel ?? 1)];
      final u = uPlane.bytes[r * uPlane.bytesPerRow + c * (uPlane.bytesPerPixel ?? 1)];
      out[idx++] = v;
      out[idx++] = u;
    }
  }
  return out;
}

// ---------- RGBA bitmap -> NV21 (route A offline frames) ----------
//
// Decoded video frames (route A extracts JPEG bitmaps from the
// recorded mp4) arrive as RGBA pixels; the FaceMesh pipeline takes
// NV21. This is the bitmap counterpart of the camera-plane splice
// above: BT.601 limited-range conversion (the same coefficients
// Android uses for camera YUV, so offline frames land in the same
// value space as live ones), chroma from the 2x2 block average.
// Odd dimensions are cropped to even (NV21 subsampling requires
// it). Pure function - unit-tested on synthetic pixels.

int _y601(int r, int g, int b) =>
    (((66 * r + 129 * g + 25 * b + 128) >> 8) + 16).clamp(0, 255);
int _u601(int r, int g, int b) =>
    (((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128).clamp(0, 255);
int _v601(int r, int g, int b) =>
    (((112 * r - 94 * g - 18 * b + 128) >> 8) + 128).clamp(0, 255);

({Uint8List bytes, int width, int height}) nv21FromRgba(
    Uint8List rgba, int width, int height) {
  final w = width & ~1, h = height & ~1;
  if (w < 2 || h < 2 || rgba.length < width * height * 4) {
    return (bytes: Uint8List(0), width: 0, height: 0);
  }
  final out = Uint8List(w * h * 3 ~/ 2);
  int idx = 0;
  for (int r = 0; r < h; r++) {
    for (int c = 0; c < w; c++) {
      final p = (r * width + c) * 4;
      out[idx++] = _y601(rgba[p], rgba[p + 1], rgba[p + 2]);
    }
  }
  for (int r = 0; r < h; r += 2) {
    for (int c = 0; c < w; c += 2) {
      var rs = 0, gs = 0, bs = 0;
      for (final (dr, dc) in const [(0, 0), (0, 1), (1, 0), (1, 1)]) {
        final p = ((r + dr) * width + (c + dc)) * 4;
        rs += rgba[p];
        gs += rgba[p + 1];
        bs += rgba[p + 2];
      }
      final ra = rs ~/ 4, ga = gs ~/ 4, ba = bs ~/ 4;
      out[idx++] = _v601(ra, ga, ba); // NV21: V before U
      out[idx++] = _u601(ra, ga, ba);
    }
  }
  return (bytes: out, width: w, height: h);
}
