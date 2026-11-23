// Web/desktop stub: no platform channel, no FFI pipeline. Returning
// null tells the save flow "route A unsupported here" and it falls
// back to the live-stream frames (on web the recorder stub collects
// none, so the waveform card reports insufficient data, as before).
import 'frame_sampling.dart';

Future<OfflineIrisResult?> analyzeRecordedVideo(String videoPath,
        {AnalysisProgressCallback? onProgress}) async =>
    null;

/// No camera characteristics on this platform: the framing
/// distance falls back to its nominal-FOV estimate (build29,
/// item 5).
Future<(double focalMm, double sensorWidthMm)?>
    cameraFocalPhysical() async => null;
