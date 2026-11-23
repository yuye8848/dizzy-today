// Web stub: no FFI plugin, so no iris frames are ever collected.
import 'dart:typed_data';

import 'package:camera/camera.dart';

import 'iris_waveform.dart';

class IrisRecorder {
  Future<void> get ready async {}
  Future<void> init() async {}
  void begin() {}
  void onFrame(CameraImage img, int sensorOrientation) {}
  void onNv21Frame(
      Uint8List bytes, int width, int height, int rotationDegrees) {}
  List<FrameLandmarks> end() => const [];
  void dispose() {}
  Map<String, dynamic> get stats =>
      const {'submitted': 0, 'completed': 0, 'no_mesh': 0};
}
