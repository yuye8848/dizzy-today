// Iris capture analysis (roadmap step 7 wiring, 2026-11-11).
//
// Pure-Dart layer between the recorder (which produces FrameLandmarks
// during a recording) and the UI / sidecar file:
//   - JSON serialization of the frame series (the .wave.json sidecar
//     next to each recording's .mp4 / .gyro.json, so every number can
//     be re-derived later from the stored frames);
//   - achieved frame rate of the capture;
//   - the per-recording tri-state GATE. The v4.1d detector passed its
//     frozen acceptance gate only inside its validated envelope
//     (fps >= 20, noise sigma <= 0.03 u). Real-device measurement
//     (2026-11-11) confirmed sigma is comfortably inside the envelope
//     in bright AND dim light (0.0057 / 0.0112 u), but dim light drops
//     the landmark rate to ~15 fps, where the frozen grid shows
//     detection falling to 70% overall and 11% for beats >= 3 Hz.
//     So the tri-state is shown only when THIS recording's own fps and
//     noise estimate fall inside the envelope; otherwise the waveform
//     is displayed with a quality note and no tri-state verdict
//     (same shape as the data model's qc=poor -> insufficient_quality
//     invariant). The raw v4.1d verdict is always kept in the sidecar.
//     Build26 adds the invariant's other half: when the caller
//     supplies the capture-time live-QC code and it is 'poor', the
//     display abstains (gate reason 'poorCaptureQc') - through
//     build25 that code was a display label only and never gated.

import 'dart:convert';
import 'dart:math' as math;

import 'iris_waveform.dart';
import 'iris_waveform_v3.dart';
import 'iris_waveform_v4_1.dart';

const double kGateMinFps = 20.0;
// The gate compares the detector's OWN noise estimate (sigmaHat of the
// fused series) against the frozen envelope. Calibration from the
// frozen sweep (sweep_results_v3_2026-11-11.csv): nominal sigma 0.03 u
// reads sigmaHat median 0.0234 / p90 0.0275; nominal 0.04 reads median
// 0.0309. So sigmaHat <= 0.028 is the faithful translation of the
// frozen "sigma <= 0.03 u" envelope line - NOT 0.03, which would
// quietly widen the envelope to nominal ~0.038.
//
// Build18 (audit proposal 2, signed off 2026-11-22): the sigma line is
// PER CHAIN. The 0.028 line was calibrated on the live-stream chain;
// the route-A offline chain (mp4 transcode + downscale + JPEG
// re-inference) measures a systematically higher noise floor on the
// same eye (build16 baseline: sigmaHat 0.0811 offline vs 0.0105 live;
// audit diagnosis: ~7.7x broadband jitter), so offline frames gate
// against 0.09 while the live-stream line stays 0.028. The audit grid
// showed the wider line is safe ONLY because the channel-B
// noise-folding false positives (P4) were fixed first: at 0.028 /
// 0.05 / 0.09 the grid's displayed false-positive count is 0/42 at
// every line.
const double kGateMaxSigmaULive = 0.028;
const double kGateMaxSigmaUOffline = 0.09;

/// Legacy name: the pre-build18 single line, equal to the live one.
const double kGateMaxSigmaU = kGateMaxSigmaULive;

/// Which acquisition chain produced the frames being gated. The gate
/// compares like with like: a line calibrated on one chain must not
/// judge the other (audit discipline: 门线随链).
enum FrameSource { liveStream, offlineFrames }

double gateSigmaLine(FrameSource source) => source == FrameSource.offlineFrames
    ? kGateMaxSigmaUOffline
    : kGateMaxSigmaULive;

/// The 'source' field of a stored sidecar, mapped back to the chain
/// that produced its frames (for re-derivation on the detail/report
/// pages). Pre-route-A sidecars have no 'source' field; those frames
/// came from the live recorder by construction.
FrameSource frameSourceFromSidecar(Map<String, dynamic> sidecar) =>
    sidecar['source'] == 'offline_frames'
        ? FrameSource.offlineFrames
        : FrameSource.liveStream;

// ---------- serialization ----------

List<double>? _ptJson(Pt? p) => p == null ? null : [p.x, p.y];

Pt? _ptFrom(Object? v) {
  if (v is List && v.length == 2) {
    return Pt((v[0] as num).toDouble(), (v[1] as num).toDouble());
  }
  return null;
}

Map<String, dynamic> frameToJson(FrameLandmarks f) => {
      't': f.tMs,
      'il': _ptJson(f.irisL),
      'ir': _ptJson(f.irisR),
      'cli': _ptJson(f.canthusLi),
      'clo': _ptJson(f.canthusLo),
      'cri': _ptJson(f.canthusRi),
      'cro': _ptJson(f.canthusRo),
      'c': f.confidence,
    };

FrameLandmarks frameFromJson(Map<String, dynamic> j) => FrameLandmarks(
      tMs: (j['t'] as num).toInt(),
      irisL: _ptFrom(j['il']),
      irisR: _ptFrom(j['ir']),
      canthusLi: _ptFrom(j['cli']),
      canthusLo: _ptFrom(j['clo']),
      canthusRi: _ptFrom(j['cri']),
      canthusRo: _ptFrom(j['cro']),
      confidence: (j['c'] as num?)?.toDouble() ?? 1.0,
    );

String framesToJson(List<FrameLandmarks> frames) =>
    jsonEncode([for (final f in frames) frameToJson(f)]);

List<FrameLandmarks> framesFromJson(String s) => [
      for (final j in jsonDecode(s) as List)
        frameFromJson(j as Map<String, dynamic>)
    ];

// ---------- capture metrics ----------

double captureFps(List<FrameLandmarks> frames) {
  if (frames.length < 2) return 0;
  final spanMs = frames.last.tMs - frames.first.tMs;
  if (spanMs <= 0) return 0;
  return (frames.length - 1) / (spanMs / 1000.0);
}

double? _eyeDispH(Pt? iris, Pt? inner, Pt? outer) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  return (iris.x - (inner.x + outer.x) / 2) / w;
}

/// Fused horizontal eye-position series (eye-width units, median
/// removed) for the waveform chart; frames with no usable eye are
/// skipped.
List<double> displaySeriesH(List<FrameLandmarks> frames) {
  final raw = <double>[];
  for (final f in frames) {
    if (f.confidence < 0.5) continue;
    final l = _eyeDispH(f.irisL, f.canthusLi, f.canthusLo);
    final r = _eyeDispH(f.irisR, f.canthusRi, f.canthusRo);
    final v = (l != null && r != null) ? (l + r) / 2 : (l ?? r);
    if (v != null) raw.add(v);
  }
  if (raw.isEmpty) return raw;
  final sorted = List<double>.from(raw)..sort();
  final med = sorted[sorted.length ~/ 2];
  return [for (final v in raw) v - med];
}

// ---------- gated analysis ----------

class CaptureAnalysis {
  final WaveformResultV3 result;
  // Channel that produced the suspected verdict per axis ('A1' | 'A2' |
  // 'B' | 'A1+A2' | ... ; 'none' when not suspected). v4.1d promotion
  // (closing, 2026-12-03): the detector's own channel labels, carried
  // so the sidecar records which channel fired without changing the
  // result type or any downstream consumer.
  final String channelH;
  final String channelV;
  final double fps;
  final double sigmaU; // horizontal-axis noise estimate of this recording
  // Vertical-axis noise estimate (build18, audit proposal 4): the
  // gate now judges max(sigmaU, sigmaUV) - through build17 only the
  // horizontal floor was gated, so a verdict could be displayed on
  // an axis whose noise was never measured against any line.
  final double sigmaUV;
  // The chain the frames came from and the sigma line the gate
  // actually applied (build18, audit proposal 2); both land in the
  // sidecar so the gate outcome can be re-derived exactly.
  final FrameSource source;
  final double sigmaGateLineU;
  // The capture-time live-QC code of the recording that produced
  // these frames ('good' | 'marginal' | 'poor'), when the caller
  // knows it (build26, workflow B). Null for callers with no
  // capture context (offline sweeps, synthetic series).
  final String? captureQc;
  final bool triAllowed;
  final String gateReason; // ok | lowFps | highNoise | insufficientData | poorCaptureQc
  final TriState displayTri; // raw verdict when allowed, else insufficientQuality
  final List<double> seriesH;
  // Diagnostics (build13): on the user's phone two recordings in a
  // row read sigma exactly 0.0000 with an abstention, which is the
  // signature of the detector's low-valid-frames early exit - but
  // the card showed neither the frame count nor the valid fraction,
  // so the failing stage could not be told apart from the outside.
  final int frameCount;
  final double validFractionH;
  final double rawFps; // all-frames rate, forensics only (gate uses fps)
  // True when the detector abstained before estimating a noise floor
  // (too few frames / too few valid frames): sigmaU is then the
  // placeholder 0, NOT a measurement, and must never be printed as
  // one (audit 5-2: build11/13 cards showed "sigma: 0.0000 u" for
  // abstentions and a whole debugging round chased it as a value).
  final bool sigmaAbstained;
  // Same placeholder convention for the vertical axis (build18).
  final bool sigmaVAbstained;
  const CaptureAnalysis({
    required this.result,
    this.channelH = 'none',
    this.channelV = 'none',
    required this.fps,
    required this.sigmaU,
    required this.sigmaUV,
    required this.source,
    required this.sigmaGateLineU,
    required this.captureQc,
    required this.triAllowed,
    required this.gateReason,
    required this.displayTri,
    required this.seriesH,
    required this.frameCount,
    required this.validFractionH,
    required this.rawFps,
    required this.sigmaAbstained,
    required this.sigmaVAbstained,
  });

  int get beatCount =>
      math.max(result.horizontal.beatCount, result.vertical.beatCount);

  /// The noise value the sigma gate compared against
  /// [sigmaGateLineU]: the worse of the two axes (build18). Only
  /// meaningful when neither axis abstained.
  double get sigmaGateValueU => math.max(sigmaU, sigmaUV);
}

/// Frame rate of the USABLE frames only (at least one eye's
/// displacement computable, confidence >= 0.5). The frozen gate
/// envelope's "fps >= 20" describes the rate of frames the detector
/// can actually consume; counting geometry-less frames (audit
/// 2026-11-12) lets a capture pass the fps line on frames the
/// detector never sees.
///
/// Calibre (build21, A/B batch 2026-11-22 candidate 0, adopted):
/// the rate is 1000 / median inter-frame gap of the counted frames,
/// NOT the (count - 1) / span form used through build20. The span
/// form is dragged below the true sampling rate by every
/// dropped-frame gap and by end-point arithmetic on short clips -
/// clinical reference CR-03 measured 19.976 against a 20 fps plan
/// and was gated off by 0.024 fps; the median-gap form reads the
/// modal sampling interval the detector actually consumes and
/// restores 20.000 there. De-duplication still dominates the
/// duplicated-source construction (a 10 fps source repeated
/// frame-by-frame reads 10.000, not 20).
///
/// Known cost, disclosed rather than hidden: the median reads the
/// MODAL rate, so a capture whose usable frames survive in one
/// dense cluster (e.g. 20 fps for the first half, 2 fps for the
/// second) passes the fps gate on its surviving cluster. The
/// verdict then stands on the surviving segments - the detector
/// judges per gap-bounded segment (>= 300 ms gaps split), and
/// validFraction / frame counts stay in the sidecar for audit.
/// Pinned by test/build21_fps_median_test.dart, construction E.
double validFps(List<FrameLandmarks> frames) {
  var first = -1, last = -1, count = 0;
  final dtsMs = <int>[];
  FrameLandmarks? prevCounted;
  for (final f in frames) {
    if (f.confidence < 0.5) continue;
    final l = _eyeDispH(f.irisL, f.canthusLi, f.canthusLo);
    final r = _eyeDispH(f.irisR, f.canthusRi, f.canthusRo);
    if (l == null && r == null) continue;
    // Duplicate frames (audit 2026-11-21): the same source frame
    // returned for several plan timestamps is not a new sample and
    // must not inflate the achieved rate - the gate's "fps >= 20"
    // is a statement about unique frames per second.
    if (prevCounted != null && framesIdentical(f, prevCounted)) continue;
    // Inter-frame gap of the counted (usable, de-duplicated)
    // frames, for the median-gap calibre above.
    if (prevCounted != null) dtsMs.add(f.tMs - prevCounted.tMs);
    prevCounted = f;
    if (first < 0) first = f.tMs;
    last = f.tMs;
    count++;
  }
  if (count < 2 || last <= first || dtsMs.isEmpty) return 0;
  dtsMs.sort();
  final mid = dtsMs.length ~/ 2;
  final medMs = dtsMs.length.isOdd
      ? dtsMs[mid].toDouble()
      : (dtsMs[mid - 1] + dtsMs[mid]) / 2.0;
  if (medMs <= 0) return 0;
  return 1000.0 / medMs;
}

CaptureAnalysis analyzeCapture(List<FrameLandmarks> framesIn,
    {FrameSource source = FrameSource.liveStream, String? captureQc}) {
  // Defensive sort: the v3 detector assumes a monotone time base
  // (diffs, segments); async collection can deliver out of order.
  final frames = List.of(framesIn)
    ..sort((a, b) => a.tMs.compareTo(b.tMs));
  final fps = validFps(frames);
  // v4.1d promotion (closing, 2026-12-03): the frozen v4.1d detector is
  // the production algorithm. Its per-axis verdicts share the AxisVerdict
  // type with v3, so the result adapts losslessly into the existing
  // WaveformResultV3 shape; the triggering channels travel on the
  // analysis record (and the sidecar) instead. The v4.1d source itself
  // (iris_waveform_v4_1.dart) is NOT edited here; only this call site
  // changes. Display mapping (validFrac thresholds, insufficientQuality
  // logic) below is byte-identical to the v3 wiring.
  final res41 = analyzeIrisSeriesV41(frames, V41Config.full);
  final res = WaveformResultV3(
    horizontal: res41.horizontal,
    vertical: res41.vertical,
    combined: res41.combined,
  );
  final sigma = res.horizontal.noiseSigmaU;
  final sigmaV = res.vertical.noiseSigmaU;
  final line = gateSigmaLine(source);
  final String reason;
  // An axis that abstained leaves noiseSigmaU at exactly 0 (a
  // measured floor is clamped to >= 0.004). The sigma gate must
  // never read that placeholder as "noiseless" - on EITHER axis
  // (build18, audit proposal 4; the horizontal-only version of this
  // hole is what the P1 discipline is about). With the shared-
  // landmark fusion both axes consume identical valid sets, so a
  // single-axis abstention is structurally near-unreachable today;
  // the branch keeps the gate honest if that ever diverges.
  if (frames.length < 10 ||
      res.combined == TriState.insufficientQuality ||
      sigma == 0 ||
      sigmaV == 0) {
    reason = 'insufficientData';
  } else if (captureQc == 'poor') {
    // Capture-QC gate (build26, workflow B): the data model's
    // standing invariant is qc=poor -> tri_state=
    // insufficient_quality (真机σ实测_2026-11-11 states the
    // fps/sigma gate as ISOMORPHIC to it), but through build25
    // only the fps/sigma half was implemented here - the live-QC
    // code travelled in the record meta as a display label and
    // never gated the verdict. Device evidence 2026-11-23: a
    // baseline the app itself graded 质量：差 (head tilted 78 deg,
    // face at the frame edge) still displayed 疑似眼震 with 207
    // beats - the frozen detector cannot tell a rhythmic
    // sawtooth in the LANDMARK ESTIMATE (mesh ringing on a
    // foreshortened face) from a true 5-7 Hz nystagmus, and at
    // that frequency the two are the same waveform. What kept
    // the incident record honest was its own capture QC, and it
    // was not consulted. With captureQc 'poor' the display
    // abstains; the RAW verdict stays in the sidecar (tri_raw,
    // beats) for audit, exactly like the fps/sigma gates.
    // Checked before lowFps/highNoise: a poor capture is the
    // user-actionable root cause, and fps/sigma measured on a
    // poor capture are downstream of it. 'marginal' does NOT
    // gate - the invariant names 'poor' only.
    reason = 'poorCaptureQc';
  } else if (fps < kGateMinFps) {
    reason = 'lowFps';
  } else if (math.max(sigma, sigmaV) > line) {
    reason = 'highNoise';
  } else {
    reason = 'ok';
  }
  final allowed = reason == 'ok';
  return CaptureAnalysis(
    result: res,
    channelH: res41.channelH,
    channelV: res41.channelV,
    fps: fps,
    sigmaU: sigma,
    sigmaUV: sigmaV,
    source: source,
    sigmaGateLineU: line,
    captureQc: captureQc,
    triAllowed: allowed,
    gateReason: reason,
    displayTri: allowed ? res.combined : TriState.insufficientQuality,
    seriesH: displaySeriesH(frames),
    frameCount: frames.length,
    validFractionH: res.horizontal.validFraction,
    rawFps: captureFps(frames),
    // The detector's abstention exits leave noiseSigmaU at exactly 0;
    // a measured floor is clamped to >= 0.004, so 0 unambiguously
    // means "not measured".
    sigmaAbstained: sigma == 0,
    sigmaVAbstained: sigmaV == 0,
  );
}

/// The .wave.json sidecar: analysis summary + the full frame series,
/// so any reported number can be re-derived offline. Direction values
/// are IMAGE-frame (axis-local). The anatomical reading of the
/// horizontal value is the mirror of the image value - see
/// [anatomicalFastPhaseDirection] and the build28 sign audit
/// (镜面方向核对_2026-11-23.md in the project archive).
Map<String, dynamic> waveSidecar(
  List<FrameLandmarks> frames,
  CaptureAnalysis a, {
  required String mode,
  Map<String, dynamic>? recorderStats,
  Map<String, dynamic>? extract,
}) =>
    {
      'version': 1,
      'mode': mode,
      // Route A (2026-11-12): where the analysed frames came from.
      // 'offline_frames' = extracted from the recorded mp4 after the
      // fact (authoritative; [extract] carries the achieved sample
      // rate and, on failure, the reason the frame list is empty).
      // 'live_stream' = the legacy in-recording recorder (web /
      // platforms without route A, and pre-route-A records have no
      // 'source' field at all).
      'source': extract == null ? 'live_stream' : 'offline_frames',
      'extract': ?extract,
      'frames': frames.length,
      'valid_h': a.validFractionH,
      'fps': a.fps,
      // Build21: the calibre of 'fps' - median inter-frame gap of
      // the counted frames (see validFps). Recorded for the same
      // reason as 'sigma_gate' below: a stored number's meaning must
      // be re-derivable from the record itself. Sidecars written
      // before build21 carry the span-based value under the same
      // 'fps' key and have no 'fps_basis' field.
      'fps_basis': 'median_dt',
      'fps_raw': a.rawFps,
      'recorder': ?recorderStats,
      // null when the detector abstained: 0 would read as a measured
      // noise floor of zero, which is physically impossible here.
      'sigma_u_h': a.sigmaAbstained ? null : a.sigmaU,
      // Build18: the vertical floor under the same null-on-abstain
      // convention, and the sigma line the gate applied (per chain,
      // see gateSigmaLine) - together with 'source' these make the
      // recorded gate outcome exactly re-derivable.
      'sigma_u_v': a.sigmaVAbstained ? null : a.sigmaUV,
      'sigma_gate': a.sigmaGateLineU,
      'gate': a.gateReason,
      // Build26: the capture-QC code the gate was given, so a
      // 'poorCaptureQc' outcome is re-derivable from the record
      // alone. Absent on pre-build26 sidecars.
      'capture_qc': ?a.captureQc,
      'tri_allowed': a.triAllowed,
      'tri_raw': a.result.combined.name,
      'tri_display': a.displayTri.name,
      // v4.1d promotion: which channel produced the suspected verdict per
      // axis ('none' when not suspected). Additive keys; old sidecars
      // without them still parse (readers use nullable lookups).
      'channel_h': a.channelH,
      'channel_v': a.channelV,
      'beats_h': a.result.horizontal.beatCount,
      'beats_v': a.result.vertical.beatCount,
      'dir_h_image': a.result.horizontal.fastPhaseDirection,
      'dir_v_image': a.result.vertical.fastPhaseDirection,
      'series': [for (final f in frames) frameToJson(f)],
    };

/// Anatomical fast-phase direction for a stored IMAGE-frame
/// direction (build28, item 8 - the mirror audit; full text in the
/// project archive: 镜面方向核对_2026-11-23.md).
///
/// The audit traced every transform between the front camera's
/// sensor and the detector's label: both acquisition chains hand
/// the FaceMesh pipeline UNMIRRORED frames (the camera plugin's
/// stream and the recorded mp4 are raw sensor geometry; the
/// extractor applies rotation only; the plugin's mirrorHorizontal
/// defaults to false at every layer and is never overridden), and
/// every transform in the chain is a proper rotation or a uniform
/// scale - no reflection exists in code. The analysed image
/// therefore keeps the sensor's chirality: the subject's own left
/// appears on the image's RIGHT, exactly as in a rear-camera photo
/// of the subject. Consequences:
///
///  * horizontal: the anatomical direction is the MIRROR of the
///    image value - dir_h_image 'right' (fast phase toward image
///    right) is a fast phase toward the subject's anatomical
///    LEFT, and vice versa. Reading the stored value as anatomy
///    without this flip states the direction backwards.
///  * vertical: image down is anatomical down for an upright
///    face, so 'down'/'up' pass through unchanged.
///
/// Status: ADJUDICATED on device 2026-11-23. The one link code
/// could not settle - whether the handset's camera stack really
/// delivers unmirrored front frames - was decided by the
/// 20-second directed-gaze protocol from the audit report: the
/// user's 13:50 baseline (build28) matched the pre-registered
/// prediction segment for segment (look own-left -> plateau
/// ABOVE the waveform midline, look own-right -> BELOW), so the
/// conversion below is the settled mapping on this device, and
/// build29 wires it into the presentation layer
/// ([anatomicalFastPhaseDirections]: the detail card and the PDF
/// report, suspected records only). The sidecar keeps the
/// image-frame fields under their honest names, and the
/// detector itself is untouched: its labels stay image-frame,
/// as its frozen sweep defined them.
String? anatomicalFastPhaseDirection(String? imageDirection,
    {required bool horizontal}) {
  if (imageDirection == null) return null;
  if (!horizontal) return imageDirection;
  return switch (imageDirection) {
    'right' => 'left',
    'left' => 'right',
    _ => imageDirection,
  };
}

/// The anatomical fast-phase directions of one analysis, as
/// presentation tokens (build29, item 3): the horizontal axis
/// converted by [anatomicalFastPhaseDirection], the vertical
/// passed through, horizontal first, absent axes omitted. The
/// tokens are the detector's own direction words ('left' /
/// 'right' / 'up' / 'down') in ANATOMICAL space; surfaces
/// localize them at render time.
List<String> anatomicalFastPhaseDirections({
  String? dirHImage,
  String? dirVImage,
}) {
  final out = <String>[];
  final h = anatomicalFastPhaseDirection(dirHImage, horizontal: true);
  if (h != null) out.add(h);
  final v = anatomicalFastPhaseDirection(dirVImage, horizontal: false);
  if (v != null) out.add(v);
  return out;
}

/// The route-A extract block of a .wave.json sidecar, read back for
/// display (build17). Through build16 the block was written but
/// never read: when offline analysis failed, the waveform card
/// showed the generic "quality too low" line over all-zero stats,
/// and the actual reason (extract.error) sat unread on disk - a
/// failed analysis was indistinguishable from a judged recording.
class WaveExtractInfo {
  final bool ok;
  final String? error;

  /// Bitmaps pulled from the mp4 (build17 sidecars store this as
  /// 'extracted_count'; build16 stored the same count as
  /// 'extracted' - the parser accepts both).
  final int extractedCount;

  /// Frames that produced a usable mesh and fed the analysis.
  final int framesUsed;

  /// Which native extraction implementation served the pass
  /// (build22 sidecars store 'extract_impl': 'mediacodec_seq',
  /// 'retriever_fallback' or 'retriever'). Null on sidecars written
  /// before build22 - the record then simply predates the label.
  final String? extractImpl;

  const WaveExtractInfo({
    required this.ok,
    this.error,
    this.extractedCount = 0,
    this.framesUsed = 0,
    this.extractImpl,
  });

  /// The analysis itself failed: the card must say so, with the
  /// reason, instead of dressing the failure up as a quality
  /// judgement over zero frames.
  bool get failed => !ok || error != null;

  /// Extraction worked but not one frame produced a face mesh.
  bool get noFaceFrames => !failed && extractedCount > 0 && framesUsed == 0;
}

/// Parse the 'extract' block of a decoded sidecar. Returns null
/// when the sidecar carries no extract block (live-stream records,
/// pre-route-A records) - the card then renders as before.
WaveExtractInfo? parseWaveExtract(Map<String, dynamic> sidecar) {
  final e = sidecar['extract'];
  if (e is! Map) return null;
  int asInt(Object? v) => v is num ? v.toInt() : 0;
  return WaveExtractInfo(
    ok: e['ok'] == true,
    error: e['error'] as String?,
    extractedCount: asInt(e['extracted_count'] ?? e['extracted']),
    framesUsed: asInt(e['frames_used']),
    extractImpl: e['extract_impl'] as String?,
  );
}
