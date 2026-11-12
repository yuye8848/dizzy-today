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
