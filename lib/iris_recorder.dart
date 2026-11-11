// Conditional export: the MediaPipe plugin is FFI-based and has no web
// build, so the recorder is real on mobile/desktop and a no-op stub on
// web (keeps the web preview compiling).
export 'iris_recorder_stub.dart'
    if (dart.library.ffi) 'iris_recorder_real.dart';
