// Build23: pure decision logic for the record page's live QC and
// exposure stabilisation. Everything here is a pure function/class
// over plain numbers so the verdicts that used to be tangled inside
// the page state can be unit-tested with constructed frame statistics
// (test/build23_qc_test.dart).
//
// Why this exists (device evidence 2026-11-22, caregiver mode): the
// preview oscillated between near-black and normal while the chips
// simultaneously claimed "light OK" and "eyes not found" on a clear
// frontal face. Root causes in the pre-build23 page code:
//  * preview exposure/focus were never locked - the only lock sat in
//    _startCapture, AFTER the record tap, on whatever value the
//    still-hunting auto-exposure happened to hold at that instant;
//  * the low-light fill was driven directly by the 2 Hz dark verdict
//    with no hysteresis, so in a dim room lit mainly by the screen
//    the fill toggled the very brightness it measures - a feedback
//    oscillator, and the latched chip verdict was routinely half a
//    period out of phase with the preview on screen;
//  * the light verdict was a whole-frame mean (threshold 40) that a
//    bright background can lift over the line while the face itself
//    is crushed black;
//  * the "eyes" chip never looked at eyes at all: it reported ML
//    Kit's faces.isNotEmpty, so an over-close face cropped by the
//    frame edges (the actual blocker in both screenshots) was
//    misreported as "eyes not found".

/// Luminance/sharpness statistics of one sampled frame's Y plane.
class LumaStats {
  final double mean;

  /// Fraction of sampled pixels at or below [kBlackPixelValue] -
  /// pixels crushed to (near) black, whatever the frame mean says.
  final double blackFraction;

  /// Laplacian variance on the sampled grid (sharpness proxy).
  final double laplacianVariance;
  const LumaStats(this.mean, this.blackFraction, this.laplacianVariance);
}

/// Y value at/below which a pixel counts as crushed black.
const int kBlackPixelValue = 16;

/// Per-frame dark call, unchanged mean line: mean below 40 is dark.
const double kDarkMeanThreshold = 40;

/// A frame whose sampled pixels are mostly crushed black is dark
/// even when a bright background lifts the whole-frame mean over
/// [kDarkMeanThreshold] - a near-black face must never pass.
const double kDarkBlackFraction = 0.60;

/// Strided-grid statistics over a Y plane, byte-for-byte the sampling
/// the record page used before build23 (every 8th pixel), plus the
/// black fraction. [bytes] is the plane's byte list, [stride] its
/// bytes-per-row.
LumaStats lumaStatsFromYPlane(List<int> bytes, int width, int height, int stride) {
  double sum = 0;
  int cnt = 0, black = 0;
  for (int r = 0; r < height; r += 8) {
    for (int c = 0; c < width; c += 8) {
      final v = bytes[r * stride + c];
      sum += v;
      if (v <= kBlackPixelValue) black++;
      cnt++;
    }
  }
  final mean = cnt == 0 ? 0.0 : sum / cnt;
  final blackFraction = cnt == 0 ? 1.0 : black / cnt;
  double lsum = 0, lsum2 = 0;
  int lcnt = 0;
  for (int r = 8; r < height - 8; r += 8) {
    for (int c = 8; c < width - 8; c += 8) {
      final lap = 4 * bytes[r * stride + c] -
          bytes[(r - 8) * stride + c] -
          bytes[(r + 8) * stride + c] -
          bytes[r * stride + c - 8] -
          bytes[r * stride + c + 8];
      lsum += lap;
      lsum2 += lap * lap;
      lcnt++;
    }
  }
  final lmean = lcnt == 0 ? 0.0 : lsum / lcnt;
  final lvar = lcnt == 0 ? 0.0 : lsum2 / lcnt - lmean * lmean;
  return LumaStats(mean, blackFraction, lvar);
}

/// The per-frame dark verdict: dark when the mean is under the line
/// OR the frame is mostly crushed black. A near-black frame fails by
/// construction on both clauses.
bool isDarkFrame(double mean, double blackFraction) =>
    mean < kDarkMeanThreshold || blackFraction > kDarkBlackFraction;

/// Hysteresis over [isDarkFrame] for the fill light and the light
/// chip, so the state cannot flip at the sampler's 2 Hz rate: it
/// turns dark on the first dark frame (a black frame fails at once),
/// and clears only after [brightSamples] consecutive clearly-bright
/// frames. The band between the two calls keeps the previous state.
class DarkHysteresis {
  DarkHysteresis({this.brightSamples = 2});
  final int brightSamples;
  bool dark = false;
  int _brightStreak = 0;

  bool update(
      {required bool frameDark,
      required double mean,
      required double blackFraction}) {
    if (frameDark) {
      dark = true;
      _brightStreak = 0;
      return dark;
    }
    // Clearly bright: comfortably above the dark mean line and
    // almost nothing crushed black.
    if (mean > 64 && blackFraction < 0.30) {
      _brightStreak++;
      if (_brightStreak >= brightSamples) dark = false;
    } else {
      _brightStreak = 0;
    }
    return dark;
  }

  void reset() {
    dark = false;
    _brightStreak = 0;
  }
}

/// Graded face verdict for the QC chip. The pre-build23 chip had two
/// states and one of them lied; the grade names the actual blocker.
enum FaceGrade {
  /// Face present, fully in frame, eyes visible.
  ok,

  /// No face detected at all.
  noFace,

  /// A face is there but cropped by the frame (over-close): its box
  /// spans the frame on an axis or touches both opposite edges. The
  /// fix is distance, and the chip must say so.
  tooClose,

  /// Face present and in frame, but both eyes read closed/hidden.
  eyesNotVisible,
}

/// Grade one detection result. [left]/[top]/[right]/[bottom] are the
/// face bounding box in the raw frame's pixel space ([frameWidth] x
/// [frameHeight]); the edge tests are symmetric, so they hold in any
/// rotation. Eye-open probabilities come from ML Kit classification;
/// when the device reports neither (null), visibility is not judged
/// and an in-frame face passes.
FaceGrade gradeFace({
  required bool facePresent,
  double? left,
  double? top,
  double? right,
  double? bottom,
  double? frameWidth,
  double? frameHeight,
  double? leftEyeOpen,
  double? rightEyeOpen,
}) {
  if (!facePresent) return FaceGrade.noFace;
  if (left != null &&
      top != null &&
      right != null &&
      bottom != null &&
      frameWidth != null &&
      frameHeight != null &&
      frameWidth > 0 &&
      frameHeight > 0) {
    final spansW = (right - left) > 0.95 * frameWidth;
    final spansH = (bottom - top) > 0.95 * frameHeight;
    final touchesLR = left <= 1 && right >= frameWidth - 1;
    final touchesTB = top <= 1 && bottom >= frameHeight - 1;
    if (spansW || spansH || touchesLR || touchesTB) {
      return FaceGrade.tooClose;
    }
  }
  if (leftEyeOpen != null &&
      rightEyeOpen != null &&
      leftEyeOpen < 0.35 &&
      rightEyeOpen < 0.35) {
    return FaceGrade.eyesNotVisible;
  }
  return FaceGrade.ok;
}

/// Freshness tracker for the graded face verdict (build26,
/// workflow A). Device evidence 2026-11-23: the caregiver record
/// page showed all-green QC chips - "eyes in frame" included -
/// over a preview of the ceiling with only the top of a head in
/// frame, 18 s into a recording. The pre-build26 page had three
/// compounding failure modes, all of the shape "an old or absent
/// measurement poses as a current one":
///  * the face grade started at [FaceGrade.ok], so before the
///    first check ever completed the chip already claimed success;
///  * a sampled frame's verdicts were published only when its
///    async face check completed AND was still the newest sample
///    started - with detection latency above the 500 ms sampler
///    period every result was discarded as "stale", freezing the
///    chips at their initial values for whole recordings;
///  * a check that hung (or a busy flag that never cleared) froze
///    the grade at its last value indefinitely - the previous
///    grade "standing" was treated as a feature.
/// This tracker makes the effective verdict a function of the
/// last COMPLETED check and the clock: a grade is shown only
/// while its check is at most [staleMs] old; after that - or
/// before any check has completed at all - the honest verdict
/// is [FaceGrade.noFace] ("we cannot currently see a face").
/// 1500 ms = three sampler periods at the page's 2 Hz: a face
/// that leaves the frame is normally caught by the next completed
/// check within ~1 s, and the expiry is the backstop for checks
/// that stop completing altogether.
class FaceVerdictTracker {
  FaceVerdictTracker({this.staleMs = 1500});
  final int staleMs;
  FaceGrade? _grade;
  int? _completedMs;

  void onCompleted(FaceGrade grade, int nowMs) {
    _grade = grade;
    _completedMs = nowMs;
  }

  bool get hasCompleted => _completedMs != null;

  bool isFreshAt(int nowMs) =>
      _completedMs != null && nowMs - _completedMs! <= staleMs;

  FaceGrade gradeAt(int nowMs) =>
      isFreshAt(nowMs) ? _grade! : FaceGrade.noFace;
}

/// Publish gate for overlapping async checks (build26): each
/// started check takes the next sequence number; a completion is
/// published only when it belongs to the most recently STARTED
/// check and that check has not published before. The pre-build26
/// rule - discard a completion whenever a newer sample had merely
/// STARTED - threw away every result whenever detection latency
/// exceeded the sampler period, which is the "face in frame but
/// never recognised" half of the 2026-11-23 report. Publishing
/// the latest started check on completion keeps the verdict as
/// fresh as the detector can actually deliver, and the
/// [FaceVerdictTracker] expiry bounds how long any published
/// grade may stand.
class LatestCallGate {
  int _started = 0;
  int _published = 0;

  int begin() => ++_started;

  bool accept(int seq) {
    if (seq != _started || seq <= _published) return false;
    _published = seq;
    return true;
  }
}

/// What the exposure stabiliser wants the page to do after a sample.
enum ExposureAction { none, lock, unlock }

/// Decides when auto-exposure has converged enough to lock, and when
/// a locked exposure no longer matches the scene. Fed the sampled
/// frame means (~2 Hz) during preview only; the page never feeds it
/// while recording, so a recording's lock is never released mid-clip.
///
/// Lock rule: the last [stableSamples] means span no more than
/// [stableBand] of their average. Unlock rule: [unlockSamples]
/// consecutive means outside [unlockLow]x-[unlockHigh]x the locked
/// mean - the scene really changed (lights switched, room changed),
/// not a flicker.
class ExposureStabilizer {
  ExposureStabilizer({
    this.stableSamples = 4,
    this.stableBand = 0.12,
    this.unlockLow = 0.55,
    this.unlockHigh = 1.7,
    this.unlockSamples = 3,
  });
  final int stableSamples;
  final double stableBand;
  final double unlockLow;
  final double unlockHigh;
  final int unlockSamples;

  bool locked = false;
  double? lockedMean;
  final List<double> _window = [];
  int _shiftStreak = 0;

  ExposureAction onSample(double mean) {
    if (locked) {
      final lm = lockedMean!;
      if (mean < lm * unlockLow || mean > lm * unlockHigh) {
        _shiftStreak++;
        if (_shiftStreak >= unlockSamples) {
          locked = false;
          lockedMean = null;
          _window.clear();
          _shiftStreak = 0;
          return ExposureAction.unlock;
        }
      } else {
        _shiftStreak = 0;
      }
      return ExposureAction.none;
    }
    _window.add(mean);
    if (_window.length > stableSamples) _window.removeAt(0);
    if (_window.length == stableSamples) {
      var sum = 0.0, lo = double.infinity, hi = double.negativeInfinity;
      for (final v in _window) {
        sum += v;
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
      final avg = sum / stableSamples;
      if (avg > 0 && (hi - lo) <= stableBand * avg) {
        locked = true;
        lockedMean = avg;
        _window.clear();
        return ExposureAction.lock;
      }
    }
    return ExposureAction.none;
  }

  void reset() {
    locked = false;
    lockedMean = null;
    _window.clear();
    _shiftStreak = 0;
  }
}
