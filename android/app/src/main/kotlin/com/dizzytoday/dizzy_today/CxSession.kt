package com.dizzytoday.dizzy_today

import android.content.Context
import android.util.Size
import android.view.View
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.SurfaceOrientedMeteringPointFactory
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.FallbackStrategy
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.Recording
import androidx.camera.video.VideoCapture
import androidx.camera.video.VideoRecordEvent
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

// Build32 (item A): the hand-rolled CameraX capture session.
//
// Why this exists when the camera plugin's Android implementation
// is itself CameraX: on the user's handset the plugin's image
// stream still starves the moment video recording starts
// (build31 device evidence: preview verdicts fine, recording
// verdicts permanently "detecting" - completions simply stop
// arriving, while the recorded mp4 analyses clean end-to-end).
// This session binds Preview + VideoCapture(Recorder) +
// ImageAnalysis(YUV_420_888, KEEP_ONLY_LATEST) to ONE camera
// session, so the analysis frames and the recording come from
// the same use-case group the platform schedules together.
//
// Wire protocol (channels registered in MainActivity):
//   MethodChannel "dizzy_today/camerax"
//     startSession()            -> {ok: true} | error
//     startRecording({path})    -> true | false
//     stopRecording()           -> {ok, error?} (waits for the
//                                  Recorder's Finalize event, so
//                                  a true ok means the mp4 at the
//                                  requested path is complete)
//     lockCapture({locked})     -> bool (best-effort AE/AF hold
//                                  via a centre metering point
//                                  with auto-cancel disabled)
//     sessionDiag()             -> {camera_error: Int?} - the
//                                  asynchronous camera-open
//                                  error code observed from
//                                  CameraState (build34: the
//                                  bind's success is not
//                                  evidence the camera opened;
//                                  this is where its failure
//                                  reports, for qc_diag)
//     stopSession()             -> null
//   EventChannel "dizzy_today/camerax_frames"
//     {nv21: ByteArray, width, height, rotation, tsMs} - the
//     analysis frames converted to NV21, throttled to ~15 fps;
//     the Dart side feeds them to the SAME mesh/QC pipeline the
//     plugin stream used to feed.
//   Platform view "dizzy_today/camerax_preview" - a PreviewView
//   (FILL_CENTER, like the plugin preview's BoxFit.cover).
//
// Video caliber matches the plugin path it replaces: HD-first
// quality selector (1280x720 coded, rotation carried in the
// file metadata), no audio. The recorded file lands directly
// at the path Dart passes - the record store's own
// media/proto/<stamp>.mp4 - so route A's probe/extract caliber
// (rotation metadata, width <= 1280) is unchanged.
class CxSessionManager(private val activity: MainActivity) {
    @Volatile
    var previewView: PreviewView? = null

    @Volatile
    var frameSink: EventChannel.EventSink? = null

    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private var provider: ProcessCameraProvider? = null
    private var videoCapture: VideoCapture<Recorder>? = null
    private var camera: androidx.camera.core.Camera? = null
    private var recording: Recording? = null

    @Volatile
    private var sessionLive = false

    // Build34 (item 1): the asynchronous camera-open error,
    // observed from CameraState after every bind.
    // bindToLifecycle returning without throwing is NOT
    // evidence the camera opened - CameraX reports open
    // failures asynchronously through CameraState, and
    // build32 had no observer, so on the user's handset the
    // failure (whatever it was) arrived unnamed and the page
    // trusted the bind. Kept on the manager so the Dart side
    // can read it back (sessionDiag) and land it in qc_diag;
    // null while the camera reports no error.
    @Volatile
    var cameraErrorCode: Int? = null
        private set

    @Volatile
    private var lastForwardNs = 0L

    private val finalizeLatch = AtomicReference<CountDownLatch?>()
    @Volatile
    private var finalizeError: String? = null

    fun startSession(result: io.flutter.plugin.common.MethodChannel.Result) {
        val pv = previewView
        if (pv == null) {
            result.error("no_preview", "preview view not created yet", null)
            return
        }
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            try {
                val prov = future.get()
                provider = prov
                val preview = Preview.Builder().build().also {
                    it.setSurfaceProvider(pv.surfaceProvider)
                }
                val analysis = ImageAnalysis.Builder()
                    .setResolutionSelector(
                        androidx.camera.core.resolutionselector.ResolutionSelector
                            .Builder()
                            .setResolutionStrategy(
                                androidx.camera.core.resolutionselector
                                    .ResolutionStrategy(
                                        Size(640, 480),
                                        androidx.camera.core.resolutionselector
                                            .ResolutionStrategy
                                            .FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER))
                            .build())
                    .setBackpressureStrategy(
                        ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(
                        ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                    .build()
                analysis.setAnalyzer(analysisExecutor) { proxy ->
                    forwardFrame(proxy)
                }
                val recorder = Recorder.Builder()
                    .setQualitySelector(
                        QualitySelector.fromOrderedList(
                            listOf(Quality.HD, Quality.SD),
                            FallbackStrategy.lowerQualityOrHigherThan(
                                Quality.SD)))
                    .build()
                val vc = VideoCapture.withOutput(recorder)
                videoCapture = vc
                val rotation = pv.display?.rotation
                    ?: android.view.Surface.ROTATION_0
                preview.targetRotation = rotation
                analysis.targetRotation = rotation
                vc.targetRotation = rotation
                prov.unbindAll()
                camera = prov.bindToLifecycle(
                    activity,
                    CameraSelector.DEFAULT_FRONT_CAMERA,
                    preview, analysis, vc)
                // Build34 (item 1): watch the camera's own
                // state from here on. A bind that "succeeded"
                // can still be followed by an asynchronous
                // open error; the latest error code is kept
                // for the Dart side's qc_diag (sessionDiag).
                // Cleared first, so a previous session's error
                // can never be credited to this one.
                cameraErrorCode = null
                camera?.cameraInfo?.cameraState?.observe(activity) { state ->
                    state?.error?.let { cameraErrorCode = it.code }
                }
                sessionLive = true
                result.success(mapOf("ok" to true))
            } catch (e: Exception) {
                sessionLive = false
                result.error("bind_failed", e.message, null)
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    // Analysis frames -> NV21 -> Dart. Throttled BEFORE the
    // conversion (~15 fps): the consumers sample at 2 Hz (QC)
    // and self-throttle (iris pipeline busy flag), so a higher
    // rate would only burn the CPU the encoder needs.
    private fun forwardFrame(proxy: ImageProxy) {
        try {
            if (!sessionLive) return
            val now = System.nanoTime()
            if (now - lastForwardNs < 66_000_000L) return
            lastForwardNs = now
            val frame = mapOf(
                "nv21" to yuvToNv21(proxy),
                "width" to proxy.width,
                "height" to proxy.height,
                "rotation" to proxy.imageInfo.rotationDegrees,
                "tsMs" to System.currentTimeMillis())
            val sink = frameSink ?: return
            // EventSink calls belong on the main thread.
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                try {
                    sink.success(frame)
                } catch (_: Exception) {
                }
            }
        } catch (_: Exception) {
        } finally {
            proxy.close()
        }
    }

    // YUV_420_888 -> NV21 honouring each plane's row/pixel
    // strides (front cameras commonly deliver padded rows and
    // semi-planar chroma; neither may be assumed contiguous).
    private fun yuvToNv21(proxy: ImageProxy): ByteArray {
        val w = proxy.width
        val h = proxy.height
        val out = ByteArray(w * h * 3 / 2)
        val yPlane = proxy.planes[0]
        val uPlane = proxy.planes[1]
        val vPlane = proxy.planes[2]
        val yBuf = yPlane.buffer
        var pos = 0
        for (r in 0 until h) {
            val rowBase = r * yPlane.rowStride
            for (c in 0 until w) {
                out[pos++] = yBuf.get(rowBase + c * yPlane.pixelStride)
            }
        }
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer
        for (r in 0 until h / 2) {
            val uRow = r * uPlane.rowStride
            val vRow = r * vPlane.rowStride
            for (c in 0 until w / 2) {
                out[pos++] = vBuf.get(vRow + c * vPlane.pixelStride)
                out[pos++] = uBuf.get(uRow + c * uPlane.pixelStride)
            }
        }
        return out
    }

    fun startRecording(path: String): Boolean {
        val vc = videoCapture ?: return false
        if (recording != null) return false
        finalizeError = null
        return try {
            val pending = vc.output.prepareRecording(
                activity, FileOutputOptions.Builder(File(path)).build())
            // No withAudioEnabled(): the app's recordings are
            // silent by design (the plugin path ran enableAudio:
            // false as well).
            recording = pending.start(
                ContextCompat.getMainExecutor(activity)) { event ->
                if (event is VideoRecordEvent.Finalize) {
                    finalizeError = if (event.hasError()) {
                        "record_error_${event.error}"
                    } else {
                        null
                    }
                    finalizeLatch.get()?.countDown()
                }
            }
            true
        } catch (e: Exception) {
            recording = null
            false
        }
    }

    // Stops the active recording and waits (on the caller's
    // background thread) for the Finalize event, so an ok here
    // means the mp4 is complete at its path - the Dart side
    // treats it exactly like the plugin's stopVideoRecording
    // file.
    fun stopRecording(): Pair<Boolean, String?> {
        val rec = recording ?: return false to "not_recording"
        val latch = CountDownLatch(1)
        finalizeLatch.set(latch)
        return try {
            rec.stop()
            recording = null
            if (!latch.await(6, TimeUnit.SECONDS)) {
                false to "finalize_timeout"
            } else {
                (finalizeError == null) to finalizeError
            }
        } catch (e: Exception) {
            recording = null
            false to (e.message ?: "stop_failed")
        }
    }

    // Best-effort exposure/focus hold, the CameraX counterpart
    // of the plugin path's ExposureMode.locked + FocusMode
    // .locked: a centre metering point whose auto-cancel is
    // disabled holds both AF and AE at the metered state.
    // Unlocking cancels focus/metering entirely.
    fun lockCapture(locked: Boolean): Boolean {
        val cam = camera ?: return false
        return try {
            if (locked) {
                val factory = SurfaceOrientedMeteringPointFactory(1f, 1f)
                val point = factory.createPoint(0.5f, 0.5f)
                val action = FocusMeteringAction.Builder(point)
                    .disableAutoCancel()
                    .build()
                cam.cameraControl.startFocusAndMetering(action)
            } else {
                cam.cameraControl.cancelFocusAndMetering()
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    fun stopSession() {
        sessionLive = false
        try {
            recording?.stop()
        } catch (_: Exception) {
        }
        recording = null
        try {
            provider?.unbindAll()
        } catch (_: Exception) {
        }
        camera = null
        videoCapture = null
    }

    fun release() {
        stopSession()
        analysisExecutor.shutdown()
    }
}

// The platform view: a PreviewView in FILL_CENTER (the plugin
// preview was shown with BoxFit.cover - same crop semantics).
class CxPreviewView(
    context: Context,
    private val manager: CxSessionManager,
) : PlatformView {
    private val previewView = PreviewView(context).apply {
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
    }

    init {
        manager.previewView = previewView
    }

    override fun getView(): View = previewView

    override fun dispose() {
        if (manager.previewView === previewView) {
            manager.previewView = null
        }
    }
}

class CxPreviewFactory(
    private val manager: CxSessionManager,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CxPreviewView(context, manager)
}
