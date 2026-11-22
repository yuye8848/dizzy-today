// Route A (2026-11-12): offline iris analysis from the recorded mp4.
//
// Real-device verdict (build15): with the legacy Camera2 AND with
// CameraX, the camera image stream still starves the moment video
// recording starts - the live recorder only ever collected the
// frames from the ~1 s gap between begin() and startVideoRecording()
// (17-20 frames per clip, while the pure-stream sigma page collected
// 431-670 frames on the same phone). So the analysis chain no longer
// depends on the live stream: after the mp4 lands on disk, frames
// are extracted from the video file itself and run through the SAME
// MediaPipe pipeline (see video_frames_real.dart). This file holds
// the pure, unit-tested pieces: the sampling plan and the result
// contract shared by the real and stub implementations.

import 'iris_waveform.dart';

/// Which timestamps (ms into the video) to extract, and the rate
/// that plan actually achieves. When the raw plan would exceed
/// [maxFrames], the samples are respaced evenly over the whole
/// duration - the achieved rate drops, and that drop is WRITTEN to
/// the sidecar (extract.sample_fps), never silent.
class SamplePlan {
  final List<int> timesMs;
  final double targetFps;
  final double effectiveFps; // timesMs.length / duration seconds
  const SamplePlan({
    required this.timesMs,
    required this.targetFps,
    required this.effectiveFps,
  });
}

SamplePlan planSamples({
  required int durationMs,
  double targetFps = 20,
  // Build18 (audit proposal 1, signed off 2026-11-22): the cap was
  // 600 through build17, which structurally broke the gate's
  // fps >= 20 line for any recording over 30 s (600 frames respaced
  // over 30.6 s read 19.6 fps and could never pass). At 1200 the
  // 20 fps plan holds for recordings up to 60 s. The cost is ~2x
  // extraction + inference time on long clips; the 180 s hard
  // budget in analyzeRecordedVideo remains the backstop.
  int maxFrames = 1200,
}) {
  if (durationMs <= 0 || targetFps <= 0 || maxFrames <= 0) {
    return SamplePlan(
        timesMs: const [], targetFps: targetFps, effectiveFps: 0);
  }
  var n = (durationMs * targetFps / 1000).floor();
  if (n < 1) n = 1;
  if (n > maxFrames) n = maxFrames;
  // Even spacing with the last sample strictly inside the video:
  // t_i = i * duration / n for i in [0, n).
  final times = [for (var i = 0; i < n; i++) (i * durationMs / n).round()];
  return SamplePlan(
    timesMs: times,
    targetFps: targetFps,
    effectiveFps: n / (durationMs / 1000.0),
  );
}

/// Split [times] into consecutive chunks of at most [chunkSize]
/// (build17: the native extractor is driven chunk by chunk from
/// Dart so progress can be reported and a deadline enforced between
/// chunks; a single 600-frame platform call reported nothing for
/// minutes on the user's phone).
List<List<int>> chunkTimes(List<int> times, int chunkSize) {
  if (chunkSize <= 0) throw ArgumentError.value(chunkSize, 'chunkSize');
  final out = <List<int>>[];
  for (var i = 0; i < times.length; i += chunkSize) {
    final end = i + chunkSize > times.length ? times.length : i + chunkSize;
    out.add(times.sublist(i, end));
  }
  return out;
}

/// One progress tick of the offline analysis (build17). [done] is
/// the number of frames completed in [stage] out of [total]; the UI
/// renders it as "extracting frames x/N" then "analyzing x/N" so a
/// slow pass is visibly progressing instead of an endless spinner.
enum AnalysisStage { extracting, analyzing }

class AnalysisProgress {
  final AnalysisStage stage;
  final int done;
  final int total;
  const AnalysisProgress(this.stage, this.done, this.total);
}

typedef AnalysisProgressCallback = void Function(AnalysisProgress progress);

/// Rough remaining-time estimate for the analysis UI (build17),
/// from the elapsed time and the fraction of total work units
/// done (extraction frames + inference frames counted as one
/// pool). Returns null when an estimate would be a guess dressed
/// as a number - too early, too little done, or already complete;
/// the UI then shows elapsed time + progress only, never a fake
/// precise countdown. The caller rounds for display.
int? estimateAnalysisRemainingMs({
  required int elapsedMs,
  required int doneUnits,
  required int totalUnits,
}) {
  if (elapsedMs < 3000 || totalUnits <= 0 || doneUnits <= 0) return null;
  final f = doneUnits / totalUnits;
  if (f < 0.1 || f >= 1) return null;
  return (elapsedMs * (1 - f) / f).round();
}

/// Monotonic budget for one offline analysis pass (build17). The
/// clock is injectable so the timeout decision is unit-testable
/// without waiting 180 s; production uses DateTime.now.
class AnalysisClock {
  final int limitMs;
  final int Function() _nowMs;
  final int _startMs;

  AnalysisClock({required this.limitMs, int Function()? nowMs})
      : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _startMs = (nowMs ?? (() => DateTime.now().millisecondsSinceEpoch))();

  int get elapsedMs => _nowMs() - _startMs;
  int get remainingMs => limitMs - elapsedMs;
  bool get exceeded => remainingMs <= 0;

  /// Failure value for a pass that ran out of budget: names the
  /// stage and how far it got, so the sidecar and the waveform card
  /// show a reason instead of spinning forever.
  String timeoutError({required String stage, required int done, required int total}) =>
      'timeout: stage=$stage done=$done total=$total limit_ms=$limitMs';
}

/// Outcome of one offline extraction pass over a recorded video.
/// Produced by video_frames_real.dart on Android; the stub returns
/// null instead (platform unsupported -> caller keeps the legacy
/// live-stream path, which is all web/desktop ever had).
class OfflineIrisResult {
  /// Frames that produced a usable mesh, in video time order, with
  /// video-internal timestamps - the same FrameLandmarks contract
  /// the live recorder produces, so analyzeCapture / waveSidecar /
  /// WaveCard consume them unchanged.
  final List<FrameLandmarks> frames;

  /// Bitmaps successfully pulled from the mp4 (before mesh fitting).
  final int extractedCount;

  /// Video duration from its own metadata.
  final int durationMs;

  /// Achieved sampling rate: extractedCount / duration seconds.
  final double sampleFps;

  /// Null on success. On failure the frames list is empty and this
  /// says why ('probe_failed: ...', 'extract_failed: ...',
  /// 'too_few_frames: N', 'pipeline_failed: ...',
  /// 'timeout: stage=... done=... total=...'); the caller writes
  /// it into the sidecar and the waveform card shows insufficient
  /// quality - a failed extraction is never dressed up as a result.
  final String? error;

  /// Wall time of the bitmap-extraction stage and of the FaceMesh
  /// inference stage (build17; written to the sidecar so the next
  /// slow pass is diagnosable from the record, not from memory).
  final int extractMs;
  final int inferMs;

  /// Which native extraction implementation served this pass
  /// (build22): 'mediacodec_seq' (sequential MediaCodec decode),
  /// 'retriever_fallback' (codec started, then the pass switched
  /// to the retriever mid-way), or 'retriever' (retriever only).
  /// Null when extraction never ran (probe failure, unsupported
  /// platform). Written to the sidecar's extract block so a pass
  /// can be audited from the record, never guessed afterwards.
  final String? extractImpl;

  const OfflineIrisResult({
    required this.frames,
    required this.extractedCount,
    required this.durationMs,
    required this.sampleFps,
    this.error,
    this.extractMs = 0,
    this.inferMs = 0,
    this.extractImpl,
  });

  bool get ok => error == null;
}

/// Parse one native `extractFrames` response (build22). The native
/// side now answers a map {frames: [{file, tMs, ...}], impl: label};
/// the pre-build22 bare list answer is still accepted, with a null
/// impl (nothing was reported, so nothing is claimed). Malformed
/// entries are skipped, exactly as the inline parsing did before.
({List<({String file, int tMs})> frames, String? impl})
    parseExtractFramesResponse(dynamic response) {
  List<dynamic> rawList = const [];
  String? impl;
  if (response is Map) {
    final f = response['frames'];
    if (f is List) rawList = f;
    final i = response['impl'];
    if (i is String) impl = i;
  } else if (response is List) {
    rawList = response;
  }
  final frames = <({String file, int tMs})>[];
  for (final item in rawList) {
    if (item is Map) {
      final f = item['file'];
      final t = item['tMs'];
      if (f is String && t is num) {
        frames.add((file: f, tMs: t.toInt()));
      }
    }
  }
  return (frames: frames, impl: impl);
}

/// Fold one chunk's reported implementation into the pass-level
/// label (build22). A fallback, once reported, is sticky: the pass
/// DID switch implementations mid-way even if a later chunk were
/// to claim otherwise. Otherwise the latest report wins (within a
/// pass the native session's label only ever moves
/// mediacodec_seq -> retriever_fallback, or stays retriever).
String? combineExtractImpl(String? current, String? next) {
  if (next == null) return current;
  if (current == null) return next;
  if (current == 'retriever_fallback' || next == 'retriever_fallback') {
    return 'retriever_fallback';
  }
  return next;
}
