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
import 'nv21.dart';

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
  // Blind-spot counters (audit 5-4): frames the camera delivered but
  // the busy-throttle dropped, and frames lost in the adapter /
  // offset conversion, previously vanished from every count - in the
  // 13-frame incident the delivered total had to be reverse-derived
  // from fps instead of read off a counter.
  int statReceived = 0;
  int statAdapterFail = 0;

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
    statReceived = 0;
    statAdapterFail = 0;
    _t0 = DateTime.now();
    _collecting = true;
  }

  void onFrame(CameraImage img, int sensorOrientation) {
    if (_collecting) statReceived++;
    if (!_collecting || img.format.group != ImageFormatGroup.yuv420) return;
    _submitNv21(nv21FromYuv420(img), img.width, img.height, sensorOrientation);
  }

  /// Build32 (item A): the CameraX session's frames arrive
  /// already converted to NV21 (native side, CxSession.kt).
  /// Same submission path, same counters - the recorder cannot
  /// tell which capture chain fed it, which is the point: the
  /// sidecar stats stay comparable across chains.
  void onNv21Frame(
      Uint8List bytes, int width, int height, int rotationDegrees) {
    if (_collecting) statReceived++;
    if (!_collecting) return;
    _submitNv21(bytes, width, height, rotationDegrees);
  }

  void _submitNv21(
      Uint8List nv21, int width, int height, int sensorOrientation) {
    final pipe = _pipe;
    if (pipe == null || pipe.isBusy || _t0 == null) return;
    final frame = FaceMeshNv21Image.tryFromSinglePlane(
      bytes: nv21,
      width: width,
      height: height,
      bytesPerRow: width,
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
      final pw = (rot == 90 || rot == 270) ? height : width;
      final ph = (rot == 90 || rot == 270) ? width : height;
      List<Offset> offs;
      try {
        offs = mesh.landmarksAsOffsets(
            targetSize: Size(pw.toDouble(), ph.toDouble()));
      } catch (_) {
        statAdapterFail++;
        return;
      }
      final f = frameFromLandmarks(
          offs, Size(pw.toDouble(), ph.toDouble()), tMs);
      if (f != null) {
        frames.add(f);
        statCompleted++;
      } else {
        statAdapterFail++;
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
        'received': statReceived,
        'submitted': statSubmitted,
        'completed': statCompleted,
        'no_mesh': statNoMesh,
        'adapter_fail': statAdapterFail,
      };

  void dispose() {
    _collecting = false;
    try {
      _pipe?.close();
    } catch (_) {}
  }
}
