// Web/desktop stub: no platform channel, no FFI pipeline. Returning
// null tells the save flow "route A unsupported here" and it falls
// back to the live-stream frames (on web the recorder stub collects
// none, so the waveform card reports insufficient data, as before).
import 'frame_sampling.dart';

Future<OfflineIrisResult?> analyzeRecordedVideo(String videoPath,
        {AnalysisProgressCallback? onProgress}) async =>
    null;
