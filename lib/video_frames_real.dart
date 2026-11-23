// Route A (2026-11-12): offline iris analysis from the recorded mp4.
//
// Why: the camera image stream starves as soon as video recording
// starts (Camera2 AND CameraX builds alike - the live recorder only
// ever saw the ~1 s of frames before startVideoRecording). The mp4
// itself is complete, so after it lands on disk this extractor:
//   1. probes the video (duration) via the platform channel
//      (MainActivity.kt: MediaMetadataRetriever);
//   2. plans sample timestamps in Dart (frame_sampling.dart);
//   3. pulls JPEG bitmaps at those timestamps (native side rotates
//      per the video's rotation metadata and downscales to <=1280 px
//      wide, so frames arrive upright);
//   4. decodes each JPEG -> RGBA -> NV21 (nv21.dart) and runs it
//      through the SAME FaceMesh isolate pipeline the live recorder
//      and the sigma page use (FaceMeshModel.v2, landmark smoothing
//      OFF), converting via the same 5-point-fit adapter.
// The output is the same FrameLandmarks contract, so analyzeCapture
// / waveSidecar / WaveCard consume it unchanged.
//
// Build17 (2026-11-13): the build16 pass was ONE platform call for
// all 600 frames followed by a silent serial inference loop - on
// the user's phone it sat on "Analyzing recording…" for minutes
// with no progress, no timeout and no way to tell slow from stuck.
// Now the extraction is driven from Dart in chunks of
// [_extractChunkSize] timestamps per platform call, progress is
// reported per stage (extracting x/N, then analyzing x/N), stage
// timings land in the result (and from there in the sidecar), and
// the whole pass has a hard [_analysisLimitMs] budget: exceeding
// it returns a timeout FAILURE VALUE (the video itself is already
// saved by the caller before analysis starts), never a spinner.
//
// Build22 (2026-11-22): the native side now extracts through a
// sequential MediaCodec decoder (the retriever's per-frame seek
// measured ~460 ms/frame on the user's phone and ate the whole
// budget: 390/643 frames, inference never started). Each chunk
// response reports which implementation served the pass
// ('mediacodec_seq' / 'retriever_fallback' / 'retriever'); the
// reports are folded by combineExtractImpl into the result's
// extractImpl and from there into the sidecar, so the serving
// implementation is auditable from the record.
//
// Failures are VALUES, not silence: any stage that fails returns an
// OfflineIrisResult with an empty frame list and `error` set; the
// caller writes the reason into the sidecar and the card shows
// insufficient quality. A platform where route A does not exist at
// all returns null instead (the stub's answer everywhere else).

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:mediapipe_face_mesh/mediapipe_face_mesh.dart';

import 'frame_sampling.dart';
import 'iris_adapter.dart';
import 'iris_waveform.dart';
import 'nv21.dart';

const _channel = MethodChannel('dizzy_today/video_frames');

/// The front camera's physical focal data (build29, item 5):
/// (focalMm, sensorWidthMm) from CameraCharacteristics via the
/// native side, or null when the device does not report them -
/// the framing distance then uses its nominal-FOV estimate and
/// is labelled approximate either way.
Future<(double focalMm, double sensorWidthMm)?>
    cameraFocalPhysical() async {
  try {
    final r = await _channel.invokeMethod<Object?>('cameraFocal');
    if (r is Map) {
      final f = (r['focalMm'] as num?)?.toDouble();
      final w = (r['sensorWidthMm'] as num?)?.toDouble();
      if (f != null && w != null && f > 0 && w > 0) return (f, w);
    }
  } catch (_) {
    // Missing channel (tests, older native build): nominal.
  }
  return null;
}
// Build18 (audit proposal 3, signed off 2026-11-22): the width cap
// was 640 through build17. The route-A chain's noise floor is the
// project's top sensitivity risk (audit: at the real chain noise
// level, typical-excursion detection is 2/48), and the eye region's
// pixel count is the one link in that chain this constant controls:
// 1280 doubles the eye's pixels per dimension for the landmark fit.
// The cost is extraction + inference time, measured on-device at
// build18 acceptance; the 180 s budget below remains the backstop.
const _maxFrameWidth = 1280;
const _minExtractedFrames = 10;

/// Timestamps per native extraction call (build17 chunking).
const _extractChunkSize = 30;

/// Hard budget for one whole offline pass (extract + inference).
const _analysisLimitMs = 180 * 1000;

Future<FaceMeshInferencePipeline> _createIrisPipeline(
        FaceMeshModel model) async =>
    FaceMeshInferencePipeline(
      detector: await FaceDetectorProcessor.create(),
      mesh: await FaceMeshProcessor.create(model: model),
      landmarkSmoothing: null, // RAW per-frame landmarks, as live
    );

OfflineIrisResult _fail(String error,
        {int extracted = 0,
        int durationMs = 0,
        int extractMs = 0,
        int inferMs = 0,
        String? extractImpl}) =>
    OfflineIrisResult(
      frames: const [],
      extractedCount: extracted,
      durationMs: durationMs,
      sampleFps: durationMs > 0 ? extracted / (durationMs / 1000.0) : 0,
      error: error,
      extractMs: extractMs,
      inferMs: inferMs,
      extractImpl: extractImpl,
    );

void _report(AnalysisProgressCallback? cb, AnalysisStage stage, int done,
    int total) {
  if (cb == null) return;
  try {
    cb(AnalysisProgress(stage, done, total));
  } catch (_) {
    // Progress display must never take the analysis down with it.
  }
}

Future<OfflineIrisResult?> analyzeRecordedVideo(String videoPath,
    {AnalysisProgressCallback? onProgress}) async {
  if (!Platform.isAndroid) return null;
  final clock = AnalysisClock(limitMs: _analysisLimitMs);
  final swExtract = Stopwatch();
  final swInfer = Stopwatch();

  // 1) Probe.
  Map<dynamic, dynamic>? probe;
  try {
    probe = await _channel.invokeMapMethod<String, dynamic>(
        'probe', {'path': videoPath});
  } catch (e) {
    return _fail('probe_failed: $e');
  }
  final durationMs = (probe?['durationMs'] as num?)?.toInt() ?? 0;
  if (durationMs <= 0) {
    return _fail('probe_failed: durationMs=$durationMs');
  }

  // 2) Plan (pure; the achieved rate is reported, never silent).
  final plan = planSamples(durationMs: durationMs);
  final total = plan.timesMs.length;
  _report(onProgress, AnalysisStage.extracting, 0, total);

  // 3) Extract bitmaps on the native side, in Dart-driven chunks.
  // Each chunk is one platform call of at most _extractChunkSize
  // timestamps; between chunks the budget is re-checked and
  // progress reported, so a slow device shows moving numbers and
  // a stuck one fails as a value at the deadline instead of
  // spinning forever. The per-call timeout is a backstop for a
  // native call that never returns at all.
  final extracted = <({String file, int tMs})>[];
  // Build22: the implementation label the native session reports
  // per chunk, folded across the pass (a reported fallback is
  // sticky - see combineExtractImpl).
  String? passImpl;
  swExtract.start();
  try {
    final chunks = chunkTimes(plan.timesMs, _extractChunkSize);
    var startIndex = 0;
    for (var c = 0; c < chunks.length; c++) {
      if (clock.exceeded) {
        swExtract.stop();
        return _fail(
          clock.timeoutError(
              stage: 'extract', done: extracted.length, total: total),
          extracted: extracted.length,
          durationMs: durationMs,
          extractMs: swExtract.elapsedMilliseconds,
          extractImpl: passImpl,
        );
      }
      dynamic response;
      try {
        response = await _channel
            .invokeMethod<dynamic>('extractFrames', {
              'path': videoPath,
              'timesMs': chunks[c],
              'maxWidth': _maxFrameWidth,
              'startIndex': startIndex,
              'reset': c == 0,
            })
            .timeout(Duration(milliseconds: clock.remainingMs));
      } on TimeoutException {
        swExtract.stop();
        return _fail(
          clock.timeoutError(
              stage: 'extract', done: extracted.length, total: total),
          extracted: extracted.length,
          durationMs: durationMs,
          extractMs: swExtract.elapsedMilliseconds,
          extractImpl: passImpl,
        );
      }
      final parsed = parseExtractFramesResponse(response);
      passImpl = combineExtractImpl(passImpl, parsed.impl);
      extracted.addAll(parsed.frames);
      startIndex += chunks[c].length;
      _report(onProgress, AnalysisStage.extracting, extracted.length, total);
    }
  } catch (e) {
    swExtract.stop();
    return _fail('extract_failed: $e',
        extracted: extracted.length,
        durationMs: durationMs,
        extractMs: swExtract.elapsedMilliseconds,
        extractImpl: passImpl);
  }
  swExtract.stop();
  if (extracted.length < _minExtractedFrames) {
    return _fail('too_few_frames: ${extracted.length}',
        extracted: extracted.length,
        durationMs: durationMs,
        extractMs: swExtract.elapsedMilliseconds,
        extractImpl: passImpl);
  }

  // 4) Run the shared pipeline over the extracted frames, with a
  // progress tick and a budget check per frame.
  FaceMeshIsolatePipeline? pipe;
  try {
    pipe = await FaceMeshIsolatePipeline.spawn(
        _createIrisPipeline, FaceMeshModel.v2);
    final frames = <FrameLandmarks>[];
    swInfer.start();
    _report(onProgress, AnalysisStage.analyzing, 0, extracted.length);
    for (var i = 0; i < extracted.length; i++) {
      if (clock.exceeded) {
        swInfer.stop();
        return _fail(
          clock.timeoutError(
              stage: 'analyze', done: i, total: extracted.length),
          extracted: extracted.length,
          durationMs: durationMs,
          extractMs: swExtract.elapsedMilliseconds,
          inferMs: swInfer.elapsedMilliseconds,
          extractImpl: passImpl,
        );
      }
      final f = await _processOne(pipe, extracted[i].file, extracted[i].tMs);
      if (f != null) frames.add(f);
      _report(onProgress, AnalysisStage.analyzing, i + 1, extracted.length);
    }
    swInfer.stop();
    frames.sort((a, b) => a.tMs.compareTo(b.tMs));
    return OfflineIrisResult(
      frames: frames,
      extractedCount: extracted.length,
      durationMs: durationMs,
      sampleFps: extracted.length / (durationMs / 1000.0),
      extractMs: swExtract.elapsedMilliseconds,
      inferMs: swInfer.elapsedMilliseconds,
      extractImpl: passImpl,
    );
  } catch (e) {
    swInfer.stop();
    return _fail('pipeline_failed: $e',
        extracted: extracted.length,
        durationMs: durationMs,
        extractMs: swExtract.elapsedMilliseconds,
        inferMs: swInfer.elapsedMilliseconds,
        extractImpl: passImpl);
  } finally {
    try {
      pipe?.close();
    } catch (_) {}
    // The extracted JPEGs are intermediates; the mp4 is the record.
    for (final item in extracted) {
      try {
        await File(item.file).delete();
      } catch (_) {}
    }
  }
}

Future<FrameLandmarks?> _processOne(
    FaceMeshIsolatePipeline pipe, String path, int tMs) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final fi = await codec.getNextFrame();
    final img = fi.image;
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) return null;
      final nv = nv21FromRgba(
          bd.buffer.asUint8List(), img.width, img.height);
      if (nv.bytes.isEmpty) return null;
      final frame = FaceMeshNv21Image.tryFromSinglePlane(
        bytes: nv.bytes,
        width: nv.width,
        height: nv.height,
        bytesPerRow: nv.width,
      );
      if (frame == null) return null;
      // Bitmaps arrive upright (native applied the video rotation),
      // so no rotation compensation here - unlike live camera frames.
      final res = await pipe.process(frame, rotationDegrees: 0);
      final mesh = res.meshResult;
      if (mesh == null) return null;
      final size =
          ui.Size(nv.width.toDouble(), nv.height.toDouble());
      final offs = mesh.landmarksAsOffsets(targetSize: size);
      return frameFromLandmarks(offs, size, tMs);
    } finally {
      img.dispose();
    }
  } finally {
    codec.dispose();
  }
}
