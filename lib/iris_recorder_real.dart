// Iris frame recorder (roadmap step 7 wiring, 2026-11-11).
//
// Runs the same MediaPipe pipeline as the sigma measurement page
// (mediapipe_face_mesh 3.1.0, FaceMeshModel.v2, landmark smoothing OFF)
// alongside the video recording: RecordPage forwards every camera
// stream frame here while recording; frames are converted through the
// 5-point-fit adapter into FrameLandmarks and accumulated. Frame
// timestamps are stamped at SUBMISSION time so pipeline latency does
// not pollute the series. Collection is best-effort: if the plugin is
// unavailable or drops frames, the video + gyro records still stand
// and the capture simply has fewer (or zero) iris frames, which the
// analysis layer reports as insufficient data.

import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:camera/camera.dart';
import 'package:mediapipe_face_mesh/mediapipe_face_mesh.dart';

import 'iris_adapter.dart';
import 'iris_waveform.dart';

Future<FaceMeshInferencePipeline> _createIrisPipeline(FaceMeshModel model) async =>
    FaceMeshInferencePipeline(
      detector: await FaceDetectorProcessor.create(),
      mesh: await FaceMeshProcessor.create(model: model),
      landmarkSmoothing: null, // RAW per-frame landmarks
    );

class IrisRecorder {
  FaceMeshIsolatePipeline? _pipe;
  bool _collecting = false;
  DateTime? _t0;
  final List<FrameLandmarks> frames = [];
  Future<void>? _ready;
  // Session generation (audit 2026-11-12): process() futures complete
  // asynchronously; without a generation tag, a frame submitted in
  // one recording could complete during the NEXT recording and be
  // added with the old session's timestamp, corrupting the new
  // series' time base. Completions from older generations are
  // dropped.
  int _generation = 0;
  // Collection forensics for the sidecar: how many frames were
  // submitted vs how many came back usable. A wedged pipeline
  // (isBusy stuck) used to be indistinguishable from "no face".
  int statSubmitted = 0;
  int statCompleted = 0;
  int statNoMesh = 0;

  /// Completes when the pipeline spawn has settled (successfully or
  /// not). RecordPage AWAITS this before starting a capture: through
  /// build9 init() was fire-and-forget, so a recording started before
  /// the isolate finished spawning collected ZERO iris frames and the
  /// saved page silently showed no waveform card at all (user report
  /// 2026-11-12: second of three recordings had no waveform).
  Future<void> get ready => _ready ?? Future.value();

  Future<void> init() {
    return _ready ??= () async {
      try {
        _pipe = await FaceMeshIsolatePipeline.spawn(
            _createIrisPipeline, FaceMeshModel.v2);
      } catch (_) {
        _pipe = null; // Plugin unavailable: recordings stay video-only.
      }
    }();
  }

  void begin() {
    frames.clear();
    _generation++;
    statSubmitted = 0;
    statCompleted = 0;
    statNoMesh = 0;
    _t0 = DateTime.now();
    _collecting = true;
  }

  void onFrame(CameraImage img, int sensorOrientation) {
    final pipe = _pipe;
    if (!_collecting || pipe == null || pipe.isBusy || _t0 == null) return;
    if (img.format.group != ImageFormatGroup.yuv420) return;
    final frame = FaceMeshNv21Image.tryFromSinglePlane(
      bytes: nv21FromYuv420(img),
      width: img.width,
      height: img.height,
      bytesPerRow: img.width,
    );
    if (frame == null) return;
    final tMs = DateTime.now().difference(_t0!).inMilliseconds;
    final gen = _generation;
    statSubmitted++;
    pipe.process(frame, rotationDegrees: sensorOrientation).then((res) {
      if (!_collecting || gen != _generation) return;
      final mesh = res.meshResult;
      if (mesh == null) {
        statNoMesh++;
        return;
      }
      final rot = sensorOrientation;
      final pw = (rot == 90 || rot == 270) ? img.height : img.width;
      final ph = (rot == 90 || rot == 270) ? img.width : img.height;
      List<Offset> offs;
      try {
        offs = mesh.landmarksAsOffsets(
            targetSize: Size(pw.toDouble(), ph.toDouble()));
      } catch (_) {
        return;
      }
      final f = frameFromLandmarks(
          offs, Size(pw.toDouble(), ph.toDouble()), tMs);
      if (f != null) {
        frames.add(f);
        statCompleted++;
      }
    }).catchError((_) {});
  }

  List<FrameLandmarks> end() {
    _collecting = false;
    // Completions can arrive out of order; the analysis layer
    // assumes a monotone time base (diffs, segments, fps). Sort
    // here, and defensively again in analyzeCapture.
    final out = List.of(frames)
      ..sort((a, b) => a.tMs.compareTo(b.tMs));
    return out;
  }

  /// Forensics snapshot for the .wave.json sidecar.
  Map<String, dynamic> get stats => {
        'submitted': statSubmitted,
        'completed': statCompleted,
        'no_mesh': statNoMesh,
      };

  void dispose() {
    _collecting = false;
    try {
      _pipe?.close();
    } catch (_) {}
  }
}

/// Standard YUV420 -> NV21 conversion (Android camera frames).
Uint8List nv21FromYuv420(CameraImage img) {
  final w = img.width, h = img.height;
  final yPlane = img.planes[0];
  final uPlane = img.planes[1];
  final vPlane = img.planes[2];
  final out = Uint8List(w * h * 3 ~/ 2);
  int idx = 0;
  for (int r = 0; r < h; r++) {
    for (int c = 0; c < w; c++) {
      out[idx++] = yPlane.bytes[r * yPlane.bytesPerRow + c];
    }
  }
  final uvH = h ~/ 2, uvW = w ~/ 2;
  for (int r = 0; r < uvH; r++) {
    for (int c = 0; c < uvW; c++) {
      final v = vPlane.bytes[r * vPlane.bytesPerRow + c * (vPlane.bytesPerPixel ?? 1)];
      final u = uPlane.bytes[r * uPlane.bytesPerRow + c * (uPlane.bytesPerPixel ?? 1)];
      out[idx++] = v;
      out[idx++] = u;
    }
  }
  return out;
}
