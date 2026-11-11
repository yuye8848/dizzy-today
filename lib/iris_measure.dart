// Conditional export: the MediaPipe plugin is FFI-based and has no web
// build, so the measurement page is real on mobile/desktop and a stub
// on web (keeps the web preview compiling).
export 'iris_measure_stub.dart'
    if (dart.library.ffi) 'iris_measure_real.dart';
