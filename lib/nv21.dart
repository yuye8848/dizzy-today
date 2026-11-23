// Shared YUV420 -> NV21 conversion (Android camera frames).
//
// This existed in three identical copies (RecordPage QC, iris
// recorder, iris measurement page) until the 2026-11-12 audit
// flagged the drift risk: the 2026-11-11 "eyes not found" rotation
// fix landed in exactly one of the consumers. One implementation,
// three call sites.

import 'dart:math' as math;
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

// ---------- NV21 downsampling (live-QC load budget) ----------
//
// Build31 (item 2): the record page's live face check used to
// convert and detect on the FULL camera frame (720p) every
// sample, on the same handset CPU that was simultaneously
// encoding video and feeding the iris recorder - the load
// half of why live results arrived too sparsely to stay
// fresh during recordings. Face detection does not need
// 720p: the check now runs on a point-sampled reduction whose
// larger dimension is at most [maxDimension]. Point sampling
// (not averaging) is deliberate: it is O(output) with no
// intermediate buffer, and detection boxes come back in the
// reduced frame's own pixel space, where every consumer
// (gradeFace's relative edge tests, the framing fraction)
// is scale-invariant by construction.

/// The integer subsample factor that brings [width]x[height]
/// down to a larger dimension of at most [maxDimension].
/// 1 when the frame already fits.
int nv21DownsampleFactor(int width, int height, {int maxDimension = 480}) {
  final m = math.max(width, height);
  if (m <= maxDimension || maxDimension <= 0) return 1;
  return (m / maxDimension).ceil();
}

/// Point-subsample NV21 [src] ([width]x[height]) by [factor]:
/// output pixel (r, c) is input pixel (r*factor, c*factor),
/// for the Y plane and for the interleaved VU plane alike
/// (each VU pair is one chroma sample, subsampled on the
/// chroma grid). Output dimensions are even (NV21 requires
/// it) and at least 2. A factor of 1 - or a degenerate input
/// (odd dimensions, wrong length, output would vanish) -
/// returns the input unchanged: the caller always gets a
/// valid NV21 buffer with honest dimensions.
({Uint8List bytes, int width, int height}) downsampleNv21(
    Uint8List src, int width, int height, int factor) {
  if (factor <= 1 ||
      width < 2 ||
      height < 2 ||
      width.isOdd ||
      height.isOdd ||
      src.length < width * height * 3 ~/ 2) {
    return (bytes: src, width: width, height: height);
  }
  final dw = (width ~/ factor) & ~1;
  final dh = (height ~/ factor) & ~1;
  if (dw < 2 || dh < 2) return (bytes: src, width: width, height: height);
  final out = Uint8List(dw * dh * 3 ~/ 2);
  for (var r = 0; r < dh; r++) {
    final srcRow = r * factor * width;
    final dstRow = r * dw;
    for (var c = 0; c < dw; c++) {
      out[dstRow + c] = src[srcRow + c * factor];
    }
  }
  final uvSrcBase = width * height;
  final uvDstBase = dw * dh;
  final duvW = dw ~/ 2, duvH = dh ~/ 2;
  for (var r = 0; r < duvH; r++) {
    final srcRow = uvSrcBase + r * factor * width; // VU row = width bytes
    final dstRow = uvDstBase + r * dw;
    for (var c = 0; c < duvW; c++) {
      final si = srcRow + c * factor * 2;
      final di = dstRow + c * 2;
      out[di] = src[si];
      out[di + 1] = src[si + 1];
    }
  }
  return (bytes: out, width: dw, height: dh);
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
