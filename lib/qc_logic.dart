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

import 'dart:math' as math;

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

/// Asymmetric-hysteresis stabiliser over the raw face verdict
/// (build29, item 4). Device evidence 2026-11-23 (build28): with
/// the face plainly in frame, the chip intermittently flashed
/// "no face" and the voice/haptic guidance never fired. The
/// chain: on-device inference is slow, so completed checks age
/// past the FaceVerdictTracker's 1500 ms freshness window
/// between completions; the raw effective grade therefore
/// blips to noFace for a few hundred ms at a time - long enough
/// to flash the chip, too short (< the voice logic's 700 ms
/// stability rule) to ever be announced. The raw grade was
/// doing two jobs - freshness bookkeeping AND display - and
/// the display job needs the opposite temperament:
///
///  * entering noFace is CONFIRMED, never instant: either
///    [confirmCompletions] consecutive completed checks say
///    noFace, or the raw grade stays noFace continuously for
///    [confirmMs] (the clock path covers checks that stop
///    completing altogether - a hung detector still ends in an
///    honest noFace, just without the flicker);
///  * leaving a bad state is INSTANT: the first completed
///    check that sees a face again restores its grade at once;
///  * a single expiry blip can do neither: the pending clock
///    resets the moment a face grade completes or reads fresh.
///
/// This layer consumes the raw grade (completions + tracker
/// reads) and produces the DISPLAYED grade. The chips and the
/// voice guide both read the display grade, so a flash that
/// never reaches the display never reaches the speaker either.
/// The underlying counters (nNoFace for the record's QC code)
/// keep counting RAW grades - the recording-quality label is
/// not this layer's business.
class StableFaceVerdict {
  StableFaceVerdict({this.confirmCompletions = 2, this.confirmMs = 1500});
  final int confirmCompletions;
  final int confirmMs;

  FaceGrade _display = FaceGrade.noFace;
  int _noFaceStreak = 0;
  int? _pendingSinceMs;

  FaceGrade get display => _display;

  /// A check completed with [grade] (already through the
  /// LatestCallGate). Face-present grades apply immediately;
  /// noFace only counts toward confirmation.
  FaceGrade onCompleted(FaceGrade grade, int nowMs) {
    if (grade != FaceGrade.noFace) {
      _display = grade;
      _noFaceStreak = 0;
      _pendingSinceMs = null;
    } else {
      _noFaceStreak++;
      _pendingSinceMs ??= nowMs;
      if (_noFaceStreak >= confirmCompletions) {
        _display = FaceGrade.noFace;
      }
    }
    return _display;
  }

  /// Clock tick with the tracker's current raw grade (freshness
  /// already applied by the tracker). A fresh face grade clears
  /// any pending noFace clock; a sustained raw noFace confirms
  /// the display after [confirmMs].
  FaceGrade onRawTick(FaceGrade raw, int nowMs) {
    if (raw != FaceGrade.noFace) {
      _pendingSinceMs = null;
    } else if (_display != FaceGrade.noFace) {
      _pendingSinceMs ??= nowMs;
      if (nowMs - _pendingSinceMs! >= confirmMs) {
        _display = FaceGrade.noFace;
      }
    }
    return _display;
  }

  void reset() {
    _display = FaceGrade.noFace;
    _noFaceStreak = 0;
    _pendingSinceMs = null;
  }
}

/// The live QC sampler's period (build31, item 2). Named and
/// floored here because the load budget is a correctness
/// property, not a tuning detail: every sampled frame costs a
/// full NV21 conversion plus a detector run on a handset that
/// is simultaneously recording video and running the iris
/// recorder. 500 ms (2 Hz) is what the page has used since
/// build26; the floor of 300 ms is the fastest cadence the
/// guidance may ever ask for.
const int kQcSamplePeriodMs = 500;

/// What the record page's face chip may claim (build31,
/// item 2). Three states, because two was a lie: through
/// build30 the chip had face grades plus noFace, and noFace
/// was what the freshness machinery produced whenever results
/// merely STOPPED ARRIVING - during recording, CPU contention
/// (video encode + iris recorder + detector on one handset)
/// stretches detector latency until completions gap past the
/// freshness window, and the chip cried "no face" at a face
/// that never left the frame (user's build30 report: the
/// 15:26 baseline's own frames analysed clean end-to-end -
/// the recorded chain saw the face throughout; only the live
/// preview chain lost it). The doctrine now:
///
///  * [noFace] is claimed ONLY from real no-face inference
///    results, confirmed through [StableFaceVerdict]'s
///    asymmetric hysteresis (build29);
///  * when no fresh result exists - none yet, or the stream
///    has stalled - the claim is [detecting]: the last verdict
///    is kept, and presented as unverified, never converted
///    into a no-face claim by silence;
///  * [face] covers every face-present grade (ok / tooClose /
///    eyesNotVisible ride along in [LiveFaceDisplay.grade]).
enum FaceDisplayKind { face, noFace, detecting }

/// The live face display state (build31, item 2): a
/// [StableFaceVerdict] (the build29 hysteresis, unchanged -
/// it is fed ONLY real completions) plus the freshness of the
/// completion stream itself. The pre-build31 page derived its
/// raw grade from FaceVerdictTracker.gradeAt, whose expiry
/// FABRICATES noFace out of missing data; that fabrication is
/// what this class removes from the display path. The tracker
/// class remains for its own tests; the page no longer reads
/// it.
class LiveFaceDisplay {
  LiveFaceDisplay({this.staleMs = 1500});

  /// A completion is fresh for this long - the same 1500 ms
  /// the tracker era used (three sampler periods at 2 Hz).
  /// Past it, the presentation is [FaceDisplayKind.detecting],
  /// however the last verdict read.
  final int staleMs;

  final StableFaceVerdict stable = StableFaceVerdict();
  int? _lastCompletedMs;

  /// A real detector result arrived. Face-present grades
  /// apply at once; noFace counts toward the hysteresis
  /// confirmation - the only road to a noFace claim.
  void onCompleted(FaceGrade grade, int nowMs) {
    stable.onCompleted(grade, nowMs);
    _lastCompletedMs = nowMs;
  }

  /// The stabilised grade itself (kept across stalls; the
  /// presentation kind decides how it may be shown).
  FaceGrade get grade => stable.display;

  bool get hasCompleted => _lastCompletedMs != null;

  bool isFreshAt(int nowMs) =>
      _lastCompletedMs != null && nowMs - _lastCompletedMs! <= staleMs;

  FaceDisplayKind kindAt(int nowMs) {
    if (!isFreshAt(nowMs)) return FaceDisplayKind.detecting;
    return stable.display == FaceGrade.noFace
        ? FaceDisplayKind.noFace
        : FaceDisplayKind.face;
  }

  void reset() {
    stable.reset();
    _lastCompletedMs = null;
  }
}

/// Per-session QC diagnostics, landed in the recording's gyro
/// sidecar (build29, item 4b). The 2026-11-23 flicker was
/// diagnosed by inference from screenshots because nothing
/// about the live QC path was recorded; this collector makes
/// the next such report a lookup instead: how long face checks
/// actually take on the device (count / mean / max + coarse
/// buckets), how often the DISPLAYED grade changed, and how
/// long it dwelt in each state. Pure bookkeeping - it consumes
/// timestamps and grades, decides nothing.
///
/// Build31 (item 2) adds the stall record: the intervals in
/// which NO check completed for longer than [stallThresholdMs]
/// (start offset from the session's reset + duration, count /
/// total / max alongside). The build30 "face in frame, chip
/// says no face" report is exactly a stall-shaped event; with
/// the segments in the sidecar, the next report is answered
/// from the recording itself.
class QcDiagnostics {
  QcDiagnostics({this.stallThresholdMs = 1500});

  /// A completion gap longer than this is a stall segment.
  /// Matches the display freshness window: a gap past it is
  /// precisely when the presentation had no fresh data.
  final int stallThresholdMs;

  final List<int> _latencyMs = [];
  int _transitions = 0;
  String? _currentKey;
  int _sinceMs = 0;
  final Map<String, int> _dwellMs = {};
  int _epochMs = 0;
  int? _lastCompletionMs;
  final List<({int startMs, int durMs})> _stallSegments = [];
  int _stallCount = 0;
  int _stallTotalMs = 0;
  int _stallMaxMs = 0;

  void reset(int nowMs) {
    _latencyMs.clear();
    _transitions = 0;
    _currentKey = null;
    _sinceMs = nowMs;
    _dwellMs.clear();
    _epochMs = nowMs;
    _lastCompletionMs = null;
    _stallSegments.clear();
    _stallCount = 0;
    _stallTotalMs = 0;
    _stallMaxMs = 0;
  }

  /// A check completed. [nowMs] (build31) additionally feeds
  /// the stall accounting: the gap since the previous
  /// completion (or since reset, for the first) is measured
  /// against [stallThresholdMs] and recorded as a segment.
  /// Callers that pass no clock (the build29 tests) simply
  /// leave the stall record empty.
  void onCheckCompleted(int latencyMs, {int? nowMs}) {
    _latencyMs.add(latencyMs);
    if (nowMs == null) return;
    final base = _lastCompletionMs ?? _epochMs;
    final gap = nowMs - base;
    if (gap > stallThresholdMs) {
      _stallSegments
          .add((startMs: base - _epochMs, durMs: gap));
      _stallCount++;
      _stallTotalMs += gap;
      if (gap > _stallMaxMs) _stallMaxMs = gap;
    }
    _lastCompletionMs = nowMs;
  }

  void _accountDisplay(String key, int nowMs) {
    if (_currentKey == null) {
      _currentKey = key;
      _sinceMs = nowMs;
      return;
    }
    if (key == _currentKey) return;
    _dwellMs[_currentKey!] =
        (_dwellMs[_currentKey!] ?? 0) + (nowMs - _sinceMs);
    _transitions++;
    _currentKey = key;
    _sinceMs = nowMs;
  }

  /// Feed the DISPLAYED grade whenever it is (re)computed; the
  /// collector accounts dwell and counts only real changes.
  void onDisplayGrade(FaceGrade grade, int nowMs) =>
      _accountDisplay(grade.name, nowMs);

  /// Build31 (item 2): the displayed PRESENTATION state - a
  /// stall presents as 'detecting' whatever grade it kept, and
  /// the dwell record should say so, or the sidecar would
  /// credit a grade the user never actually saw claimed.
  void onDisplayKind(FaceDisplayKind kind, FaceGrade grade, int nowMs) =>
      _accountDisplay(
          kind == FaceDisplayKind.detecting ? 'detecting' : grade.name,
          nowMs);

  Map<String, dynamic> toJson(int nowMs,
      {bool? ttsAvailable,
      String? promptMode,
      String? capturePath,
      int? recAnalysisFrames,
      int? recInferencesCompleted,
      bool? cxBindOk,
      int? cxFirstFrameMs,
      bool? cxStartOk,
      bool? cxStartFailed,
      String? cxFinalizeError,
      int? cxCameraStateError}) {
    final dwell = Map<String, int>.from(_dwellMs);
    if (_currentKey != null) {
      dwell[_currentKey!] =
          (dwell[_currentKey!] ?? 0) + (nowMs - _sinceMs);
    }
    // Stall bookkeeping (build31): closed segments as
    // recorded, plus the still-open gap at [nowMs] accounted
    // provisionally (a recording that ends mid-stall must not
    // lose the stall it ended in). Segment list is capped in
    // the output; count/total/max always tell the whole story.
    final segments = <Map<String, int>>[
      for (final sg in _stallSegments)
        {'start_ms': sg.startMs, 'dur_ms': sg.durMs},
    ];
    var stallCount = _stallCount;
    var stallTotal = _stallTotalMs;
    var stallMax = _stallMaxMs;
    final openBase = _lastCompletionMs ?? _epochMs;
    final openGap = nowMs - openBase;
    if (openGap > stallThresholdMs) {
      segments.add({'start_ms': openBase - _epochMs, 'dur_ms': openGap});
      stallCount++;
      stallTotal += openGap;
      if (openGap > stallMax) stallMax = openGap;
    }
    var sum = 0, max = 0;
    final buckets = <String, int>{
      'lt250': 0,
      '250_500': 0,
      '500_1000': 0,
      '1000_2000': 0,
      'gte2000': 0,
    };
    for (final v in _latencyMs) {
      sum += v;
      if (v > max) max = v;
      if (v < 250) {
        buckets['lt250'] = buckets['lt250']! + 1;
      } else if (v < 500) {
        buckets['250_500'] = buckets['250_500']! + 1;
      } else if (v < 1000) {
        buckets['500_1000'] = buckets['500_1000']! + 1;
      } else if (v < 2000) {
        buckets['1000_2000'] = buckets['1000_2000']! + 1;
      } else {
        buckets['gte2000'] = buckets['gte2000']! + 1;
      }
    }
    return {
      'checks': _latencyMs.length,
      'latency_mean_ms':
          _latencyMs.isEmpty ? null : (sum / _latencyMs.length).round(),
      'latency_max_ms': _latencyMs.isEmpty ? null : max,
      'latency_buckets': buckets,
      'grade_transitions': _transitions,
      'grade_dwell_ms': dwell,
      'stalls': {
        'count': stallCount,
        'total_ms': stallTotal,
        'max_ms': stallMax,
        'segments': segments.take(20).toList(),
      },
      'tts_available': ?ttsAvailable,
      'prompt_mode': ?promptMode,
      // Build32 (item A): the capture chain that produced this
      // recording and its recording-window delivery counts -
      // analysis frames received while recording, and face
      // checks that COMPLETED while recording. The build31
      // failure (plugin stream starving under recording) reads
      // directly off these two numbers: frames ~0 / checks ~0
      // across a long take. Omitted when the caller has no
      // chain to report (older call sites, unit fixtures).
      'capture_path': ?capturePath,
      'rec_analysis_frames': ?recAnalysisFrames,
      'rec_inferences_completed': ?recInferencesCompleted,
      // Build34 (item 4): the CameraX attempt's vital signs,
      // so a session that fails again names its own failure.
      // Build32's sidecar could not distinguish "start
      // returned false" from "start ok, finalize errored" -
      // these fields are exactly that distinction, plus the
      // bind's own report, the first frame's arrival offset
      // (the liveness gate's evidence), and the asynchronous
      // camera-open error code the native side observed.
      // Each is omitted when the page has nothing to report
      // (plugin chain, older call sites); cx_start_failed is
      // a flag and is emitted only when true.
      'cx_bind_ok': ?cxBindOk,
      'cx_first_frame_ms': ?cxFirstFrameMs,
      'cx_start_ok': ?cxStartOk,
      'cx_start_failed': ?(cxStartFailed == true ? true : null),
      'cx_finalize_error': ?cxFinalizeError,
      'cx_camera_state_error': ?cxCameraStateError,
    };
  }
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

/// One face check's framing evidence (build29, item 5): the
/// detected face box width and the frame width, both in the raw
/// analysis frame's pixels, plus whether the box touches/spans
/// the frame edges (the same evidence gradeFace graded
/// tooClose on). Produced with every completed check that saw
/// a face; null when no face was seen.
class FramingReading {
  final double faceWidthPx;
  final double frameWidthPx;
  final bool edgeTouch;
  const FramingReading({
    required this.faceWidthPx,
    required this.frameWidthPx,
    required this.edgeTouch,
  });

  double get faceWidthFraction =>
      frameWidthPx > 0 ? faceWidthPx / frameWidthPx : 0.0;
}

/// Nominal adult face width (bizygomatic breadth) the pinhole
/// estimate divides by. Faces vary (±1.5 cm across adults is
/// normal), which is one of the two reasons every distance the
/// UI shows is labelled approximate - the other is the focal
/// fallback below.
const double kNominalFaceWidthCm = 14.0;

/// Nominal horizontal field of view assumed when the camera
/// reports no focal data. Front cameras cluster around
/// 55-70 degrees; 60 is the round middle. Under this assumption
/// the fraction bands in [framingTierFor] and the centimetre
/// bands agree by construction (see the calibration test).
const double kNominalHorizontalFovDeg = 60.0;

/// Working-distance bands (cm) for the framing tiers: the
/// capture guidance has always aimed at roughly arm's length
/// (30-40 cm); the good band leaves generous room around it.
const double kFramingTooFarCm = 55.0;
const double kFramingTooCloseCm = 24.0;

/// Focal length in pixels from the camera's physical data:
/// focalPx = focalMm / sensorWidthMm * frameWidthPx.
double focalPxFromPhysical({
  required double focalMm,
  required double sensorWidthMm,
  required double frameWidthPx,
}) =>
    focalMm / sensorWidthMm * frameWidthPx;

/// The nominal focal length in pixels for a frame of
/// [frameWidthPx] under the assumed horizontal FOV.
double nominalFocalPx(double frameWidthPx,
    {double fovDeg = kNominalHorizontalFovDeg}) {
  final halfRad = fovDeg * math.pi / 180.0 / 2;
  return frameWidthPx / (2 * math.tan(halfRad));
}

/// Pinhole distance estimate in centimetres:
/// distance = focalPx * faceRealWidth / faceWidthPx. Uses the
/// camera's real [focalPx] when the caller has it and the
/// nominal FOV focal otherwise - either way the result is an
/// estimate and the UI labels it as such. Null when the inputs
/// cannot support any estimate.
double? estimateDistanceCm({
  required double faceWidthPx,
  required double frameWidthPx,
  double? focalPx,
  double faceWidthCm = kNominalFaceWidthCm,
}) {
  if (faceWidthPx <= 0 || frameWidthPx <= 0) return null;
  final f = focalPx ?? nominalFocalPx(frameWidthPx);
  if (f <= 0) return null;
  return f * faceWidthCm / faceWidthPx;
}

/// Framing quality of one reading, in three tiers.
enum FramingTier { tooFar, good, tooClose }

/// Grade one framing reading. Edge evidence wins outright: a
/// face cut by the frame edge is too close whatever the
/// distance estimate says (it is also the failure the chips
/// already name). Otherwise the centimetre bands decide when
/// a distance exists; the fraction bands - calibrated to the
/// nominal model so the two agree - decide when it does not.
FramingTier framingTierFor({
  required double faceWidthFraction,
  required bool edgeTouch,
  double? distanceCm,
}) {
  if (edgeTouch) return FramingTier.tooClose;
  if (distanceCm != null) {
    if (distanceCm > kFramingTooFarCm) return FramingTier.tooFar;
    if (distanceCm < kFramingTooCloseCm) return FramingTier.tooClose;
    return FramingTier.good;
  }
  // Nominal calibration: fraction = nominalFocal * 14 /
  // (distance * frameWidth) = 12.12 / distance(cm), so 55 cm
  // sits at 0.220 and 24 cm at 0.505.
  if (faceWidthFraction < 0.220) return FramingTier.tooFar;
  if (faceWidthFraction > 0.505) return FramingTier.tooClose;
  return FramingTier.good;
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

/// Graded screen fill light (build28, item 7). Through build27 the
/// fill was binary: the DarkHysteresis verdict switched the screen
/// between system brightness and maximum, with a bright warm
/// surround. One step is a blunt instrument - a merely dim room got
/// the same full blast as a near-black one, and the step itself was
/// a visible flash. The policy grades the response by MEASURED
/// darkness, in four levels:
///
///   level 0  off     - the scene needs no help;
///   level 1  weak    - application brightness 0.55;
///   level 2  medium  - application brightness 0.80;
///   level 3  strong  - application brightness 1.00.
///
/// The demand bands reuse the project's existing light lines, so
/// the fill can never disagree with the light chip about what
/// "dark" means: the build23 dark line (mean < [kDarkMeanThreshold]
/// or black fraction > [kDarkBlackFraction]) is the medium band's
/// floor, and the clearly-bright band (mean > 64, black fraction
/// < 0.30, DarkHysteresis's exit condition) demands level 0.
///
/// Dynamics mirror DarkHysteresis's asymmetry, one level further:
/// darkening is adopted IMMEDIATELY (a darker scene is the failure
/// mode; the brightness ramp below smooths the visible change),
/// while brightening steps down ONE level per [brightenSamples]
/// consecutive samples whose demand sits below the current level -
/// a full descent takes three streaks, so a scene hovering at a
/// band edge cannot pump the level, and the screen's own light
/// feeding back into the measurement is absorbed by the streaks
/// plus the ramp.
class FillLightPolicy {
  FillLightPolicy({this.brightenSamples = 3});
  final int brightenSamples;

  int level = 0;
  int _brightStreak = 0;

  /// Application brightness per level; null = no override (the
  /// system brightness stands).
  static double? brightnessFor(int level) => switch (level) {
        1 => 0.55,
        2 => 0.80,
        3 => 1.0,
        _ => null,
      };

  /// The level one sampled frame's statistics call for, before
  /// hysteresis. Ordered most-severe first; every boundary is one
  /// of the project's existing light lines or a midpoint between
  /// two of them (56 sits halfway between the dark line 40 and
  /// the clearly-bright line 64+; 24 / 0.85 grade the deep-dark
  /// end the binary fill could not express).
  static int demandFor(double mean, double blackFraction) {
    if (blackFraction > 0.85 || mean < 24) return 3;
    if (blackFraction > kDarkBlackFraction || mean < kDarkMeanThreshold) {
      return 2;
    }
    if (mean < 56 || blackFraction >= 0.30) return 1;
    return 0;
  }

  /// Feed one sampled frame (the same per-sample values the light
  /// chip publishes). Returns the level now in force.
  int update(double mean, double blackFraction) {
    final demand = demandFor(mean, blackFraction);
    if (demand > level) {
      level = demand;
      _brightStreak = 0;
    } else if (demand < level) {
      _brightStreak++;
      if (_brightStreak >= brightenSamples) {
        level--;
        _brightStreak = 0;
      }
    } else {
      _brightStreak = 0;
    }
    return level;
  }

  void reset() {
    level = 0;
    _brightStreak = 0;
  }
}

/// Smooth brightness ramp for the fill light (build28, item 7):
/// the policy's level changes are TARGETS, never steps applied to
/// the screen. The page ticks [step] on a short timer and applies
/// the returned value, so a 0 -> 3 swing takes about a second of
/// even brightening instead of one flash. [restValue] is the
/// system brightness the fill returns to at level 0; [fraction]
/// expresses the current value between rest and maximum so the
/// page's bright surround can swell and fade with the same curve
/// instead of snapping with the level.
class FillBrightnessRamp {
  FillBrightnessRamp({required double restValue, this.maxStep = 0.04})
      : restValue = restValue.clamp(0.05, 1.0),
        value = restValue.clamp(0.05, 1.0),
        target = restValue.clamp(0.05, 1.0);
  final double restValue;
  final double maxStep;
  double value;
  double target;

  bool get settled => (target - value).abs() < 1e-9;

  /// 0 at rest, 1 at maximum brightness. A rest value already at
  /// maximum leaves no headroom for the fill to express, so the
  /// fraction reads 0 (no surround) rather than a permanent 1.
  double get fraction {
    final span = 1.0 - restValue;
    if (span <= 1e-9) return 0.0;
    return ((value - restValue) / span).clamp(0.0, 1.0);
  }

  /// Advance one tick toward [target] by at most [maxStep].
  /// Returns the new value when it moved, null when settled.
  double? step() {
    if (settled) return null;
    final d = target - value;
    value += d.abs() <= maxStep ? d : maxStep * d.sign;
    return value;
  }

  /// Land on the target immediately (record-start freeze: the
  /// clip must not open with a ramp still in flight).
  void snap() {
    value = target;
  }
}
