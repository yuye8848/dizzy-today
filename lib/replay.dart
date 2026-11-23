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
