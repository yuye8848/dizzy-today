// Iris jitter (sigma) measurement page - internal QA tool (2026-11-11).
//
// Purpose (iris full-chain audit 2026-11-11): the single biggest unknown in
// the project is how much MediaPipe iris landmarks jitter on a real phone
// while the user holds still. This page runs the real plugin
// (mediapipe_face_mesh 3.1.0, FaceMeshModel.v2, landmark smoothing OFF so
// we see the raw per-frame points), collects the iris-centre series in the
// eye-corner reference frame (eye-width units, same convention as
// iris_waveform.dart), and reports:
//   - frame-to-frame jitter sigma (diff stdev / sqrt(2)), per eye, in
//     eye-width units and degrees equivalent (canthus 30 mm, centre-to-
//     iris-plane 10.5 mm, theta = asin(u * 30 / 10.5));
//   - achieved landmark frame rate and face-found rate.
// The raw u-series is also saved as JSON next to the recordings so the
// numbers can be re-derived later. Nothing here feeds the tri-state
// display (P0 discipline: no tri-state until the v3 detector passes its
// frozen acceptance gate).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:mediapipe_face_mesh/mediapipe_face_mesh.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'l10n/app_localizations.dart';

Future<FaceMeshInferencePipeline> _createIrisPipeline(FaceMeshModel model) async =>
    FaceMeshInferencePipeline(
      detector: await FaceDetectorProcessor.create(),
      mesh: await FaceMeshProcessor.create(model: model),
      landmarkSmoothing: null, // RAW per-frame landmarks - smoothing would hide jitter
    );

class IrisMeasurePage extends StatefulWidget {
  const IrisMeasurePage({super.key});
  @override
  State<IrisMeasurePage> createState() => _IrisMeasurePageState();
}

class _IrisMeasurePageState extends State<IrisMeasurePage> {
  CameraController? cam;
  FaceMeshIsolatePipeline? pipe;
  bool ready = false;
  bool measuring = false;
  int secondsLeft = 0;
  Timer? countdown;
  DateTime? startAt;
  int totalFrames = 0;
  int faceFrames = 0;
  bool faceNow = false;
  // Reference-frame iris positions per frame: [tMs, lx, ly, rx, ry]
  final List<List<double>> series = [];
  String? resultText;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) return;
      final front = cams.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cams.first);
      cam = CameraController(front, ResolutionPreset.medium, enableAudio: false);
      await cam!.initialize();
      try {
        await cam!.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (_) {}
      pipe = await FaceMeshIsolatePipeline.spawn(_createIrisPipeline, FaceMeshModel.v2);
      await cam!.startImageStream(_onFrame);
      if (mounted) setState(() => ready = true);
    } catch (_) {
      // No camera / plugin unavailable: the page stays inert.
    }
  }

  int get _rotationDeg => cam?.description.sensorOrientation ?? 270;

  void _onFrame(CameraImage img) {
    if (!measuring || pipe == null || pipe!.isBusy) return;
    if (img.format.group != ImageFormatGroup.yuv420) return;
    final frame = FaceMeshNv21Image.tryFromSinglePlane(
      bytes: _yuvToNv21(img),
      width: img.width,
      height: img.height,
      bytesPerRow: img.width,
    );
    if (frame == null) return;
    totalFrames++;
    pipe!
        .process(frame, rotationDegrees: _rotationDeg)
        .then((res) => _collect(img, res))
        .catchError((_) {});
  }

  void _collect(CameraImage img, FaceMeshInferenceResult res) {
    if (!measuring || startAt == null) return;
    final mesh = res.meshResult;
    if (mesh == null) {
      if (mounted && faceNow) setState(() => faceNow = false);
      return;
    }
    final rot = _rotationDeg;
    final pw = (rot == 90 || rot == 270) ? img.height : img.width;
    final ph = (rot == 90 || rot == 270) ? img.width : img.height;
    List<Offset> offs;
    try {
      offs = mesh.landmarksAsOffsets(targetSize: Size(pw.toDouble(), ph.toDouble()));
    } catch (_) {
      return;
    }
    if (offs.length < 478) {
      if (mounted && faceNow) setState(() => faceNow = false);
      return;
    }
    Pt2 p(int i) => Pt2(offs[i].dx / pw, offs[i].dy / ph);
    // Image-left eye: corners 33 (outer) / 133 (inner), iris centre 468.
    // Image-right eye: corners 263 (outer) / 362 (inner), iris centre 473.
    List<double>? ref(Pt2 iris, Pt2 outer, Pt2 inner) {
      final w = (inner.x - outer.x).abs();
      if (w < 1e-6) return null;
      final midX = (outer.x + inner.x) / 2;
      final midY = (outer.y + inner.y) / 2;
      return [(iris.x - midX) / w, (iris.y - midY) / w];
    }

    final l = ref(p(468), p(33), p(133));
    final r = ref(p(473), p(263), p(362));
    if (l == null || r == null) return;
    faceFrames++;
    final t = DateTime.now().difference(startAt!).inMilliseconds.toDouble();
    series.add([t, l[0], l[1], r[0], r[1]]);
    if (mounted && !faceNow) setState(() => faceNow = true);
  }

  void _start() {
    series.clear();
    totalFrames = 0;
    faceFrames = 0;
    resultText = null;
    startAt = DateTime.now();
    setState(() {
      measuring = true;
      secondsLeft = 30;
    });
    countdown?.cancel();
    countdown = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => secondsLeft--);
      if (secondsLeft <= 0) _stop();
    });
  }

  Future<void> _stop() async {
    countdown?.cancel();
    if (!measuring) return;
    setState(() => measuring = false);
    final durSec = startAt == null
        ? 0.0
        : DateTime.now().difference(startAt!).inMilliseconds / 1000.0;
    final sigmaL = _sigma(1), sigmaR = _sigma(3);
    final sigma = (sigmaL + sigmaR) / 2;
    final deg = _toDeg(sigma);
    final fps = durSec > 0 ? faceFrames / durSec : 0.0;
    final faceRate = totalFrames > 0 ? faceFrames / totalFrames * 100 : 0.0;
    final s = S.of(context);
    resultText = '${s.irisTestSigma}: ${sigma.toStringAsFixed(4)} u '
        '(L ${sigmaL.toStringAsFixed(4)} / R ${sigmaR.toStringAsFixed(4)}, '
        '≈ ${deg.toStringAsFixed(2)}°)\n'
        '${s.irisTestFps}: ${fps.toStringAsFixed(1)}\n'
        '${s.irisTestFaceRate}: ${faceRate.toStringAsFixed(0)}%\n'
        '${s.irisTestFrames}: $faceFrames / $totalFrames';
    // Persist the raw series for later re-derivation.
    try {
      final dir = await getApplicationDocumentsDirectory();
      final mediaDir = Directory('${dir.path}/media/proto');
      await mediaDir.create(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await File('${mediaDir.path}/iris_sigma_$stamp.json').writeAsString(jsonEncode({
        'sigma_u': sigma,
        'sigma_deg': deg,
        'fps': fps,
        'face_rate': faceRate,
        'series': series,
      }));
    } catch (_) {}
    if (mounted) setState(() {});
  }

  // Frame-to-frame jitter: successive differences of a still signal are
  // pure noise with variance 2*sigma^2, so sigma = stdev(diff)/sqrt(2).
  double _sigma(int col) {
    if (series.length < 3) return 0;
    final diffs = <double>[];
    for (int i = 1; i < series.length; i++) {
      diffs.add(series[i][col] - series[i - 1][col]);
    }
    final mean = diffs.reduce((a, b) => a + b) / diffs.length;
    final varSum =
        diffs.map((d) => (d - mean) * (d - mean)).reduce((a, b) => a + b);
    return math.sqrt(varSum / diffs.length) / math.sqrt(2);
  }

  double _toDeg(double u) {
    final v = (u * 30 / 10.5).clamp(-1.0, 1.0);
    return math.asin(v) * 180 / math.pi;
  }

  Uint8List _yuvToNv21(CameraImage img) {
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

  @override
  void dispose() {
    countdown?.cancel();
    try {
      cam?.stopImageStream();
    } catch (_) {}
    pipe?.close();
    cam?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.irisTestTitle)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.irisTestIntro, style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 16),
            Container(
              height: 220,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (ready && cam != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CameraPreview(cam!),
                    ),
                  const Icon(Icons.circle, color: Colors.redAccent, size: 14),
                  Positioned(
                    top: 8,
                    right: 12,
                    child: Text(
                      faceNow ? '●' : '○',
                      style: TextStyle(
                          color: faceNow ? Colors.greenAccent : Colors.white54,
                          fontSize: 22),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (measuring)
              FilledButton(
                onPressed: _stop,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text('$secondsLeft s · ${s.irisTestStop}',
                      style: const TextStyle(fontSize: 20)),
                ),
              )
            else
              FilledButton(
                onPressed: ready ? _start : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(s.irisTestStart, style: const TextStyle(fontSize: 20)),
                ),
              ),
            const SizedBox(height: 16),
            if (resultText != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(resultText!,
                      style: const TextStyle(fontSize: 19, height: 1.5)),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => SharePlus.instance
                    .share(ShareParams(text: 'Dizzy Today? iris sigma test\n$resultText')),
                icon: const Icon(Icons.share),
                label: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(s.irisTestShare, style: const TextStyle(fontSize: 20)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class Pt2 {
  final double x, y;
  const Pt2(this.x, this.y);
}
