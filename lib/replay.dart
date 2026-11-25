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

import 'iris_capture.dart';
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

/// The DISPLAY geometry of a recorded video (build29, item 1).
///
/// The chain this pins: the stored landmarks live in the UPRIGHT
/// frame's fraction space (the extractor applies the mp4 rotation
/// via postRotate before the mesh runs, and the adapter normalizes
/// by the upright frame's own size). The player, however, reports
/// [VideoPlayerController.value.size] as the CODED (storage) size
/// - 1280x720 for a portrait front-camera recording - and carries
/// the display orientation separately in `rotationCorrection`
/// (degrees clockwise the content must be rotated to display).
/// Build27's zoom used `value.aspectRatio` - the STORAGE aspect -
/// to lay out the crop, so for a rotated recording the video
/// widget was boxed at the transposed aspect (16:9 instead of
/// 9:16) and the platform's rendering inside that box did not
/// preserve display fractions: the window that should have framed
/// the eyes landed on the chin/neck (device evidence 2026-11-23).
/// The fix is to do every crop computation in display space,
/// derived here - and only here - from the two reported values.
typedef VideoDisplaySize = ({double width, double height, double aspect});

VideoDisplaySize videoDisplaySize({
  required double storageWidth,
  required double storageHeight,
  required int rotationCorrection,
}) {
  var w = storageWidth, h = storageHeight;
  final rot = ((rotationCorrection % 360) + 360) % 360;
  if (rot == 90 || rot == 270) {
    final t = w;
    w = h;
    h = t;
  }
  final aspect = (w > 0 && h > 0) ? w / h : 1.0;
  return (width: w, height: h, aspect: aspect);
}

/// Layout of the ROI zoom surface for one record (build29,
/// item 1): the full frame, scaled so the window [window] spans
/// the viewport width, positioned so the window's top-left sits
/// at the viewport origin. All inputs and outputs are plain
/// numbers in display space: [window] is a display-fraction rect,
/// [displayAspect] comes from [videoDisplaySize], and the scaled
/// size keeps that aspect by construction (scaledHeight =
/// scaledWidth / displayAspect) - so the video widget's box has
/// exactly the aspect of the upright content it renders, the one
/// configuration in which every platform fit mode coincides and
/// display fractions map linearly onto the box.
typedef RoiZoomLayout = ({
  double scaledWidth,
  double scaledHeight,
  double offsetX,
  double offsetY,
  double viewportHeight,
});

RoiZoomLayout roiZoomLayout({
  required double viewportWidth,
  required double displayAspect,
  required RoiRect window,
}) {
  final aspect = displayAspect > 0 ? displayAspect : 1.0;
  final scaledWidth = viewportWidth / window.width;
  final scaledHeight = scaledWidth / aspect;
  return (
    scaledWidth: scaledWidth,
    scaledHeight: scaledHeight,
    offsetX: -window.left * scaledWidth,
    offsetY: -window.top * scaledHeight,
    viewportHeight: window.height * scaledHeight,
  );
}

/// The widest display aspect the zoom may present (build31,
/// item 3): 2:1. A viewport showing a window of aspect A is
/// viewportWidth / A tall, so this floor guarantees the
/// zoomed view is never shorter than half its width.
const double kZoomMaxWindowAspect = 2.0;

/// The window the zoom actually opens on (build31, item 3).
///
/// The stored eye crop (eyeRoiRect) is a FRACTION-space rect
/// around a nearly collinear landmark set - iris centres and
/// canthi sit on one horizontal line - so its height is a few
/// percent of the frame while its width is most of it. In
/// display space that window's aspect runs to 8:1 or worse,
/// and build29's faithful layout therefore rendered the zoom
/// as a slit a few dozen dp tall: the eyes were inside it,
/// but brow-to-lash context was not, and the user read it as
/// "the zoomed picture is not on the screen" (build30 device
/// report). The fix keeps the crop's centre and width - the
/// eyes stay where the median put them - and grows the
/// window VERTICALLY, symmetric about its centre and clamped
/// inside the frame, until its display aspect is at most
/// [maxAspect]. Windows already at or under the cap (the
/// build29 test window among them) pass through untouched,
/// so the geometry build29 pinned is unchanged wherever it
/// was already usable. The viewport then adopts this
/// window's aspect via roiZoomLayout, as before.
RoiRect zoomDisplayWindow(RoiRect window, double displayAspect,
    {double maxAspect = kZoomMaxWindowAspect}) {
  final aspect = displayAspect > 0 ? displayAspect : 1.0;
  if (window.width <= 0 || window.height <= 0 || maxAspect <= 0) {
    return window;
  }
  // Display-space aspect of the window: its width spans
  // window.width * dispW, its height window.height * dispH,
  // and dispW / dispH is the display aspect.
  final winAspect = window.width / window.height * aspect;
  if (winAspect <= maxAspect) return window;
  final targetH = window.width * aspect / maxAspect;
  if (targetH >= 1.0) {
    return (left: window.left, top: 0.0, width: window.width, height: 1.0);
  }
  final cy = window.top + window.height / 2;
  var top = cy - targetH / 2;
  if (top < 0) top = 0;
  if (top + targetH > 1.0) top = 1.0 - targetH;
  return (left: window.left, top: top, width: window.width, height: targetH);
}

/// Pan the ROI window by a drag delta, in display fractions
/// (build29, item 2): the window moves WITH the finger's content
/// drag - dragging the picture left reveals what is on its right,
/// so the window's origin shifts opposite the finger delta (the
/// viewport widget negates the pointer delta before calling).
/// The window keeps its size and is clamped inside the unit
/// frame on both axes: a window already spanning the full
/// width/height on an axis cannot move on that axis at all. Pure
/// function; the viewport widget feeds it pointer deltas divided
/// by the scaled frame size.
RoiRect shiftedRoiWindow(RoiRect window, double dxFrac, double dyFrac) {
  double clampOrigin(double origin, double size) {
    final maxOrigin = 1.0 - size;
    if (maxOrigin <= 0) return 0.0;
    return origin.clamp(0.0, maxOrigin);
  }

  return (
    left: clampOrigin(window.left + dxFrac, window.width),
    top: clampOrigin(window.top + dyFrac, window.height),
    width: window.width,
    height: window.height,
  );
}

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

/// The replay-relevant reading of one record's decoded .wave.json
/// sidecar (build35, item B): the analysis frame rate and the eye
/// crop, derived from the stored frame series exactly as the
/// detail player does. [hasSeries] separates "the sidecar carries
/// a frame series" from "the sidecar is not there / carries none"
/// - the caller (the player's loader) tracks separately whether
/// the FILE existed at all, because a record whose analysis is
/// still pending has no sidecar yet and must not be reported as
/// "no eye landmarks stored" (device evidence 2026-11-25: a
/// camerax-chain attack record whose sidecar holds all 616 frames
/// with full eye points was latched as landmark-less by a player
/// that had read the directory before the sidecar landed).
({double? fps, RoiRect? roi, bool hasSeries}) roiFromWaveSidecar(
    Map<String, dynamic> j) {
  final rawFps = (j['fps'] as num?)?.toDouble();
  final fps = (rawFps != null && rawFps > 0) ? rawFps : null;
  final series = j['series'];
  if (series is! List) return (fps: fps, roi: null, hasSeries: false);
  final frames = [
    for (final e in series)
      if (e is Map<String, dynamic>) frameFromJson(e)
  ];
  return (fps: fps, roi: eyeRoiRect(frames), hasSeries: true);
}
