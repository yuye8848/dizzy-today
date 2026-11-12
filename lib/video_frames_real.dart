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
//      per the video's rotation metadata and downscales to <=640 px
//      wide, so frames arrive upright);
//   4. decodes each JPEG -> RGBA -> NV21 (nv21.dart) and runs it
//      through the SAME FaceMesh isolate pipeline the live recorder
//      and the sigma page use (FaceMeshModel.v2, landmark smoothing
//      OFF), converting via the same 5-point-fit adapter.
// The output is the same FrameLandmarks contract, so analyzeCapture
// / waveSidecar / WaveCard consume it unchanged.
//
// Failures are VALUES, not silence: any stage that fails returns an
// OfflineIrisResult with an empty frame list and `error` set; the
// caller writes the reason into the sidecar and the card shows
// insufficient quality. A platform where route A does not exist at
// all returns null instead (the stub's answer everywhere else).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:mediapipe_face_mesh/mediapipe_face_mesh.dart';

import 'frame_sampling.dart';
import 'iris_adapter.dart';
import 'iris_waveform.dart';
import 'nv21.dart';

const _channel = MethodChannel('dizzy_today/video_frames');
const _maxFrameWidth = 640;
const _minExtractedFrames = 10;

Future<FaceMeshInferencePipeline> _createIrisPipeline(
        FaceMeshModel model) async =>
    FaceMeshInferencePipeline(
      detector: await FaceDetectorProcessor.create(),
      mesh: await FaceMeshProcessor.create(model: model),
      landmarkSmoothing: null, // RAW per-frame landmarks, as live
    );

OfflineIrisResult _fail(String error,
        {int extracted = 0, int durationMs = 0}) =>
    OfflineIrisResult(
      frames: const [],
      extractedCount: extracted,
      durationMs: durationMs,
      sampleFps: durationMs > 0 ? extracted / (durationMs / 1000.0) : 0,
      error: error,
    );

Future<OfflineIrisResult?> analyzeRecordedVideo(String videoPath) async {
  if (!Platform.isAndroid) return null;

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

  // 3) Extract bitmaps on the native side.
  List<dynamic>? rawFrames;
  try {
    rawFrames = await _channel.invokeListMethod<dynamic>('extractFrames', {
      'path': videoPath,
      'timesMs': plan.timesMs,
      'maxWidth': _maxFrameWidth,
    });
  } catch (e) {
    return _fail('extract_failed: $e', durationMs: durationMs);
  }
  final extracted = <({String file, int tMs})>[];
  for (final item in rawFrames ?? const []) {
    if (item is Map) {
      final f = item['file'];
      final t = item['tMs'];
      if (f is String && t is num) {
        extracted.add((file: f, tMs: t.toInt()));
      }
    }
  }
  if (extracted.length < _minExtractedFrames) {
    return _fail('too_few_frames: ${extracted.length}',
        extracted: extracted.length, durationMs: durationMs);
  }

  // 4) Run the shared pipeline over the extracted frames.
  FaceMeshIsolatePipeline? pipe;
  try {
    pipe = await FaceMeshIsolatePipeline.spawn(
        _createIrisPipeline, FaceMeshModel.v2);
    final frames = <FrameLandmarks>[];
    for (final item in extracted) {
      final f = await _processOne(pipe, item.file, item.tMs);
      if (f != null) frames.add(f);
    }
    frames.sort((a, b) => a.tMs.compareTo(b.tMs));
    return OfflineIrisResult(
      frames: frames,
      extractedCount: extracted.length,
      durationMs: durationMs,
      sampleFps: extracted.length / (durationMs / 1000.0),
    );
  } catch (e) {
    return _fail('pipeline_failed: $e',
        extracted: extracted.length, durationMs: durationMs);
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
