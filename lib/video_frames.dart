// Conditional export (route A, 2026-11-12): offline iris analysis
// from the recorded mp4. Real implementation on FFI platforms
// (Android via platform channel + the MediaPipe isolate pipeline),
// stub elsewhere - returns null, and the save flow keeps the legacy
// live-stream analysis, which is all web ever had.
export 'video_frames_stub.dart'
    if (dart.library.ffi) 'video_frames_real.dart';
