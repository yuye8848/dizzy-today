// Landmark adapter: MediaPipe Face Landmarker output (478 points,
// pixel coordinates) -> the pipeline's FrameLandmarks contract.
//
// The audit's "5-point iris fit" lives here: each eye's iris centre is
// the centroid of its five iris landmarks (the nominal centre point
// plus the four contour points: image-left eye 468 + 469-472,
// image-right eye 473 + 474-477). Averaging five points cuts the
// per-point jitter by roughly sqrt(5) versus the single centre point
// the v2-era code assumed. If any iris point is missing the eye falls
// back to its nominal centre point alone, and if that is missing too
// the eye is null for this frame (the detector treats it as a
// single-eye / dropped frame, per its soft-gating design).
//
// Canthi (eye-corner reference frame): image-left eye inner 133 /
// outer 33; image-right eye inner 362 / outer 263.
//
// MediaPipe emits no per-point confidence, so confidence here is
// structural: 1.0 when the full 478-point set is present, 0.0 when the
// mesh is absent/short. The detector composes its own confidence from
// tracking continuity and inter-eye agreement (audit finding 6).

import 'dart:ui';

import 'iris_waveform.dart';

const irisCentreL = 468;
const irisContourL = [469, 470, 471, 472];
const irisCentreR = 473;
const irisContourR = [474, 475, 476, 477];

Pt? _pt(List<Offset> lm, int idx, Size size) {
  if (idx < 0 || idx >= lm.length) return null;
  if (size.width <= 0 || size.height <= 0) return null;
  return Pt(lm[idx].dx / size.width, lm[idx].dy / size.height);
}

Pt? _irisFit(List<Offset> lm, int centre, List<int> contour, Size size) {
  final pts = <Pt>[];
  final c = _pt(lm, centre, size);
  if (c != null) pts.add(c);
  for (final i in contour) {
    final p = _pt(lm, i, size);
    if (p != null) pts.add(p);
  }
  if (pts.isEmpty) return null;
  // A partial contour set biases the centroid; only trust the fit when
  // the centre and at least 3 contour points are present, else fall
  // back to the nominal centre point alone. Audit 2026-11-21: when
  // the centre point itself is missing but >= 3 contour points are
  // present, their centroid is still a usable iris position - the
  // old code returned null and dropped the eye for that frame.
  if (c != null && pts.length < 4) return c;
  if (c == null && pts.length < 3) return null;
  var x = 0.0, y = 0.0;
  for (final p in pts) {
    x += p.x;
    y += p.y;
  }
  return Pt(x / pts.length, y / pts.length);
}

/// Convert one frame of 478 landmarks (pixel coords in an image of
/// [size]) at time [tMs] into the pipeline's frame contract.
/// Returns null when the mesh is absent or too short to contain the
/// iris block (indices up to 477).
FrameLandmarks? frameFromLandmarks(List<Offset> lm, Size size, int tMs) {
  if (lm.length < 478) return null;
  final irisL = _irisFit(lm, irisCentreL, irisContourL, size);
  final irisR = _irisFit(lm, irisCentreR, irisContourR, size);
  if (irisL == null && irisR == null) return null;
  return FrameLandmarks(
    tMs: tMs,
    irisL: irisL,
    irisR: irisR,
    canthusLi: _pt(lm, 133, size),
    canthusLo: _pt(lm, 33, size),
    canthusRi: _pt(lm, 362, size),
    canthusRo: _pt(lm, 263, size),
    confidence: 1.0,
  );
}
