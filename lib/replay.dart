// Replay transport helpers (build27, item 1): slow motion, frame
// stepping and waveform-tap seeking for the record detail pages.
//
// The head-pose replay is a PURE function of the video position
// (HeadPoseTrack.frameAt), so every transport in this file is
// expressed in video-position milliseconds, never in wall-clock
// time: a position reached at 0.25x, reached by stepping, or
// reached by a waveform tap is the same position and renders the
// same pose. These helpers are the only place that converts
// between the three, and they are unit-tested as such.

import 'package:flutter/foundation.dart';

import 'iris_waveform.dart';

/// One frame-step at the record's own analysis frame rate (the
/// sidecar 'fps', median-dt calibre). A non-positive or non-finite
/// rate falls back to the 20 fps grid the pose track is built on -
/// a step must always move, never vanish or explode.
int frameStepMsForFps(double fps) {
  if (fps <= 0 || fps.isNaN || fps.isInfinite) return 50;
  final ms = (1000 / fps).round();
  return ms < 1 ? 1 : ms;
}

/// Waveform tap fraction -> video position in milliseconds. The
/// waveform painter spreads the series uniformly across its width,
/// so the tap fraction IS the position fraction of the recording;
/// out-of-range taps clamp to the ends.
int fractionToMs(double fraction, int durationMs) {
  if (durationMs <= 0) return 0;
  return (fraction.clamp(0.0, 1.0) * durationMs).round();
}

/// The link between one detail page's waveform card and its
/// video/head-pose player. The player owns the controller, so the
/// card cannot seek directly: it asks through [seekToFraction],
/// the player listens to [seekRequestMs] and performs the seek.
/// [durationMs] is written by the player once the video is
/// initialized; until then a tap is a no-op (there is nothing
/// truthful to seek in yet).
class ReplayLink {
  int? durationMs;
  final ValueNotifier<int?> seekRequestMs = ValueNotifier<int?>(null);

  void seekToFraction(double fraction) {
    final d = durationMs;
    if (d == null || d <= 0) return;
    seekRequestMs.value = fractionToMs(fraction, d);
  }

  void dispose() => seekRequestMs.dispose();
}

/// An eye-region crop rectangle in normalized image coordinates
/// (the same space the stored landmarks live in).
typedef RoiRect = ({double left, double top, double width, double height});

double _medianOf(List<double> xs) {
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// The fixed eye-area crop for one record (build27 item 2): the
/// MEDIAN box of the stored per-frame eye landmarks (iris centres
/// + canthi), expanded around its centre - [expandX] of the box
/// width on each side, [expandY] of the box height. The eye strip
/// is wide and short, so the vertical expansion is the larger one:
/// the crop should hold both eyes with brow-to-lash context, not a
/// slit. Median (not mean) so blink / tracking-loss frames with
/// wild geometry cannot drag the crop. The result is ONE rect for
/// the whole record - the zoom never follows the face and never
/// jitters. Null when no frame carries any eye point, or the
/// median box is degenerate: the caller then disables the zoom
/// switch and says why, instead of zooming somewhere invented.
RoiRect? eyeRoiRect(List<FrameLandmarks> frames,
    {double expandX = 0.45, double expandY = 1.1}) {
  final lefts = <double>[], tops = <double>[], rights = <double>[], bottoms = <double>[];
  for (final f in frames) {
    final pts = <Pt>[
      if (f.irisL != null) f.irisL!,
      if (f.irisR != null) f.irisR!,
      if (f.canthusLi != null) f.canthusLi!,
      if (f.canthusLo != null) f.canthusLo!,
      if (f.canthusRi != null) f.canthusRi!,
      if (f.canthusRo != null) f.canthusRo!,
    ];
    if (pts.isEmpty) continue;
    var l = pts.first.x, r = pts.first.x, t = pts.first.y, b = pts.first.y;
    for (final p in pts) {
      if (p.x < l) l = p.x;
      if (p.x > r) r = p.x;
      if (p.y < t) t = p.y;
      if (p.y > b) b = p.y;
    }
    lefts.add(l);
    tops.add(t);
    rights.add(r);
    bottoms.add(b);
  }
  if (lefts.isEmpty) return null;
  final l = _medianOf(lefts), r = _medianOf(rights);
  final t = _medianOf(tops), b = _medianOf(bottoms);
  final w = r - l, h = b - t;
  if (w <= 0 || h <= 0) return null;
  var nw = w * (1 + 2 * expandX);
  var nh = h * (1 + 2 * expandY);
  if (nw > 1) nw = 1;
  if (nh > 1) nh = 1;
  final cx = (l + r) / 2, cy = (t + b) / 2;
  var nl = cx - nw / 2;
  var nt = cy - nh / 2;
  if (nl < 0) nl = 0;
  if (nt < 0) nt = 0;
  if (nl + nw > 1) nl = 1 - nw;
  if (nt + nh > 1) nt = 1 - nh;
  return (left: nl, top: nt, width: nw, height: nh);
}
