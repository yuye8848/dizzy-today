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
  int maxFrames = 600,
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
  /// 'too_few_frames: N', 'pipeline_failed: ...'); the caller writes
  /// it into the sidecar and the waveform card shows insufficient
  /// quality - a failed extraction is never dressed up as a result.
  final String? error;

  const OfflineIrisResult({
    required this.frames,
    required this.extractedCount,
    required this.durationMs,
    required this.sampleFps,
    this.error,
  });

  bool get ok => error == null;
}
