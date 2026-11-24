package com.dizzytoday.dizzy_today

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

// Route A (2026-11-12): frame extraction for offline iris analysis.
//
// The camera image stream starves while video recording runs, so
// the Dart side analyses the recorded mp4 itself. This channel is
// the only native piece:
//   probe(path) -> {durationMs, rotation, width, height}
//   extractFrames(path, timesMs, maxWidth, startIndex, reset)
//     -> {frames: [{file, tMs, width, height}], impl: <label>}
//     (JPEG files in cacheDir/video_frames, named f_<global index>
//     .jpg where the global index is startIndex + position within
//     timesMs; rotation metadata applied and frames downscaled so
//     Dart receives upright bitmaps of width <= maxWidth. [impl]
//     names the extraction implementation that served the pass so
//     far - 'mediacodec_seq', 'retriever_fallback' or 'retriever' -
//     and the Dart side writes it into the sidecar.)
// Build17 (2026-11-13): the Dart side drives extraction in chunks
// of <=30 timestamps per call so it can report progress and enforce
// its 180 s budget between calls - build16 made ONE call for all
// 600 frames and the UI spun blind for minutes. [reset] clears the
// frame directory (first chunk of a pass); later chunks append.
// All work runs on a single background thread; results are posted
// back to the main thread. Frames that come back null are skipped,
// so the returned list can be shorter than timesMs - the Dart side
// treats <10 frames as an extraction failure and says so.
//
// Build22 (2026-11-22): the retriever's per-frame random-access
// seek measured ~460 ms/frame on the user's phone (build21:
// 390/643 frames inside the 180 s budget), so extraction now runs
// through a per-pass session whose primary implementation is a
// sequential MediaCodec decoder (SeqFrameExtractor) that decodes
// every source frame exactly once. If the codec cannot start, the
// whole pass is served by the retriever (impl 'retriever'); if it
// fails mid-pass, the remaining timestamps switch to the retriever
// and the pass is labelled 'retriever_fallback'. Both failing
// still surfaces as the extract_failed error it always was. The
// delivered caliber is identical on every path: upright JPEG,
// width <= maxWidth, same file naming.
class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    // Build31 (item 1): the prompt-sound player. One MediaPlayer
    // reused for every cue: each play() resets it, so a new cue
    // replaces the clip in flight instead of stacking - the
    // Dart side's throttle decides WHAT may sound, this only
    // makes the sound. Held on the activity; released never
    // (the activity owns it for its whole lifetime, and a
    // one-second clip holds no scarce resource between plays).
    private var cuePlayer: MediaPlayer? = null

    // Build32 (item A): the CameraX capture session manager.
    // Created with the engine; owns the session behind the
    // "dizzy_today/camerax_preview" platform view and the
    // "dizzy_today/camerax" / "dizzy_today/camerax_frames"
    // channels (see CxSession.kt for the protocol).
    private var cxManager: CxSessionManager? = null

    override fun onDestroy() {
        cxManager?.release()
        cxManager = null
        super.onDestroy()
    }

    // The live extraction session (build22). Extraction calls run
    // on the single executor thread, so no synchronisation is
    // needed; a session is created by the first chunk of a pass
    // (reset) and reused by its later chunks.
    private var session: ExtractSession? = null

    private class ExtractSession(val path: String) {
        var retriever: MediaMetadataRetriever? = null
        var rotation = 0
        var codedW = 0
        var codedH = 0
        var seq: SeqFrameExtractor? = null
        var fellBack = false

        // 'mediacodec_seq' while the sequential decoder serves,
        // 'retriever_fallback' once a codec-started pass had to
        // switch, 'retriever' when the codec never started.
        fun implLabel(): String = when {
            fellBack -> "retriever_fallback"
            seq != null -> "mediacodec_seq"
            else -> "retriever"
        }

        fun close() {
            seq?.close()
            seq = null
            try {
                retriever?.release()
            } catch (_: Exception) {
            }
            retriever = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Build32 (item A): the CameraX capture session - one
        // session binding Preview + VideoCapture + ImageAnalysis
        // so analysis frames keep flowing while video records
        // (the plugin's image stream starves under recording on
        // the user's handset). stopRecording waits for the
        // Recorder's Finalize event on the background executor,
        // so its ok means a complete mp4 at the requested path.
        val cx = CxSessionManager(this)
        cxManager = cx
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "dizzy_today/camerax_preview", CxPreviewFactory(cx))
        io.flutter.plugin.common.EventChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "dizzy_today/camerax_frames")
            .setStreamHandler(object :
                io.flutter.plugin.common.EventChannel.StreamHandler {
                override fun onListen(
                    args: Any?,
                    sink: io.flutter.plugin.common.EventChannel.EventSink?) {
                    cx.frameSink = sink
                }

                override fun onCancel(args: Any?) {
                    cx.frameSink = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
                "dizzy_today/camerax")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startSession" -> cx.startSession(result)
                    "startRecording" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "path missing", null)
                        } else {
                            result.success(cx.startRecording(path))
                        }
                    }
                    "stopRecording" -> executor.execute {
                        val (ok, err) = cx.stopRecording()
                        mainHandler.post {
                            result.success(
                                mapOf("ok" to ok, "error" to err))
                        }
                    }
                    "lockCapture" -> {
                        val locked =
                            call.argument<Boolean>("locked") ?: false
                        result.success(cx.lockCapture(locked))
                    }
                    "sessionDiag" -> {
                        // Build34 (item 4): the asynchronous
                        // camera-open error code observed from
                        // CameraState (null while the camera
                        // reports no error). The Dart side reads
                        // it at stop time and lands it in the
                        // recording's qc_diag, so a session that
                        // fails again names its own failure.
                        result.success(
                            mapOf("camera_error" to cx.cameraErrorCode))
                    }
                    "stopSession" -> {
                        cx.stopSession()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Build31 (item 1): bundled prompt sounds. The Dart side
        // passes a Flutter asset key ('assets/cues/cue_x.mp3');
        // the clip plays on the shared MediaPlayer. Failures are
        // ordinary channel errors - the Dart side catches them
        // and the haptic channel has already fired, so a broken
        // clip can never break a recording.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dizzy_today/cue_audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> {
                        val asset = call.argument<String>("asset")
                        if (asset == null) {
                            result.error("bad_args", "asset missing", null)
                        } else {
                            try {
                                val key = FlutterInjector.instance()
                                    .flutterLoader()
                                    .getLookupKeyForAsset(asset)
                                val afd = assets.openFd(key)
                                val player = cuePlayer
                                    ?: MediaPlayer().also { cuePlayer = it }
                                player.reset()
                                afd.use {
                                    player.setDataSource(
                                        it.fileDescriptor,
                                        it.startOffset,
                                        it.length)
                                }
                                player.prepare()
                                player.start()
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("play_failed", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dizzy_today/video_frames")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Build29 (item 5): the front camera's physical
                    // focal data for the framing distance estimate.
                    // Answers {focalMm, sensorWidthMm} or null -
                    // any failure is a null, never an error: the
                    // Dart side falls back to its nominal estimate.
                    "cameraFocal" -> {
                        try {
                            val cm = getSystemService(Context.CAMERA_SERVICE)
                                as CameraManager
                            var out: Map<String, Double>? = null
                            for (id in cm.cameraIdList) {
                                val ch = cm.getCameraCharacteristics(id)
                                if (ch.get(CameraCharacteristics.LENS_FACING) !=
                                    CameraCharacteristics.LENS_FACING_FRONT) {
                                    continue
                                }
                                val focals = ch.get(
                                    CameraCharacteristics
                                        .LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                                val size = ch.get(
                                    CameraCharacteristics
                                        .SENSOR_INFO_PHYSICAL_SIZE)
                                if (focals != null && focals.isNotEmpty() &&
                                    size != null) {
                                    out = mapOf(
                                        "focalMm" to focals[0].toDouble(),
                                        "sensorWidthMm" to size.width.toDouble())
                                }
                                break
                            }
                            result.success(out)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
                    "probe" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "path missing", null)
                        } else {
                            executor.execute { probe(path, result) }
                        }
                    }
                    "extractFrames" -> {
                        val path = call.argument<String>("path")
                        val timesRaw = call.argument<List<*>>("timesMs")
                        // Fallback only - Dart always passes its
                        // _maxFrameWidth (1280 since build18).
                        val maxWidth = call.argument<Int>("maxWidth") ?: 1280
                        // Build17 chunking: [startIndex] keeps the
                        // JPEG names globally unique across chunks,
                        // [reset] (first chunk) clears stale frames.
                        val startIndex = call.argument<Int>("startIndex") ?: 0
                        val reset = call.argument<Boolean>("reset") ?: true
                        if (path == null || timesRaw == null) {
                            result.error("bad_args", "path/timesMs missing", null)
                        } else {
                            val times = timesRaw.mapNotNull { (it as? Number)?.toLong() }
                            executor.execute {
                                extract(path, times, maxWidth, startIndex, reset, result)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun probe(path: String, result: MethodChannel.Result) {
        // A probe starts a new analysis pass; drop any session a
        // previous pass left holding a hardware codec.
        if (session != null && session!!.path != path) {
            session!!.close()
            session = null
        }
        try {
            val r = MediaMetadataRetriever()
            r.setDataSource(path)
            val dur = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: -1L
            val rot = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val w = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            r.release()
            mainHandler.post {
                result.success(mapOf(
                    "durationMs" to dur, "rotation" to rot,
                    "width" to w, "height" to h))
            }
        } catch (e: Exception) {
            mainHandler.post { result.error("probe_failed", e.message, null) }
        }
    }

    // The session for this pass: reused across chunks (reset=false,
    // same path), rebuilt on a first chunk or a path change. The
    // metadata (rotation, coded size) is read once here - the same
    // retriever then serves the fallback grabs.
    private fun obtainSession(path: String, reset: Boolean): ExtractSession {
        val cur = session
        if (cur != null && cur.path == path && !reset) return cur
        cur?.close()
        val s = ExtractSession(path)
        val r = MediaMetadataRetriever()
        r.setDataSource(path)
        s.retriever = r
        s.rotation = r.extractMetadata(
            MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
        s.codedW = r.extractMetadata(
            MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
        s.codedH = r.extractMetadata(
            MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
        try {
            val q = SeqFrameExtractor()
            q.open(path)
            s.seq = q
        } catch (e: Exception) {
            // No sequential decoder for this file/device: the whole
            // pass is retriever-served and says so via implLabel().
            s.seq = null
        }
        session = s
        return s
    }

    private fun extract(path: String, timesMs: List<Long>, maxWidth: Int,
                        startIndex: Int, reset: Boolean,
                        result: MethodChannel.Result) {
        try {
            val s = obtainSession(path, reset)
            val dir = File(cacheDir, "video_frames")
            if (reset) dir.deleteRecursively()
            dir.mkdirs()
            val out = ArrayList<Map<String, Any>>()
            for ((i, tMs) in timesMs.withIndex()) {
                val f = File(dir, "f_${startIndex + i}.jpg")
                val dims = serveOne(s, tMs, maxWidth, f) ?: continue
                out.add(mapOf(
                    "file" to f.absolutePath, "tMs" to tMs,
                    "width" to dims.first, "height" to dims.second))
            }
            val impl = s.implLabel()
            mainHandler.post {
                result.success(mapOf("frames" to out, "impl" to impl))
            }
        } catch (e: Exception) {
            mainHandler.post { result.error("extract_failed", e.message, null) }
        }
    }

    // One delivered frame (upright JPEG at [file], returned dims),
    // or null when this timestamp produced no frame on either path.
    // Sequential first; any sequential failure marks the session
    // fallen back and this same timestamp is retried on the
    // retriever, so a mid-pass codec death costs one frame's detour,
    // not the pass.
    private fun serveOne(s: ExtractSession, tMs: Long, maxWidth: Int,
                         file: File): Pair<Int, Int>? {
        val seq = s.seq
        if (seq != null) {
            try {
                val frame = seq.frameAt(tMs * 1000L)
                if (frame != null) {
                    val dims = deliverNv21(frame, s.rotation, maxWidth, file)
                    if (dims != null) return dims
                    // A frame that cannot be encoded is a decode-side
                    // failure, not a missing frame: fall back below.
                }
                // frame == null: the stream produced no frames at
                // all - the retriever gets its chance at this file.
            } catch (e: Exception) {
                // Decode failure mid-pass: fall through to the
                // retriever with the fallback on the record.
            }
            s.seq = null
            seq.close()
            s.fellBack = true
        }
        val r = s.retriever ?: return null
        val bmp = grabFrame(r, tMs * 1000L, maxWidth, s.codedW, s.codedH)
            ?: return null
        return finishBitmap(bmp, s.rotation, maxWidth, file)
    }

    // Deliver one sequentially decoded frame as an upright JPEG of
    // width <= maxWidth. When the coded frame already meets the
    // caliber (no rotation, narrow enough) the NV21 is encoded
    // directly at the standard quality - one encode, the same as
    // the retriever path. Otherwise the frame detours through a
    // high-quality intermediate JPEG into a Bitmap so the shared
    // rotate + downscale code below finishes it; the intermediate
    // generation is q95 so the delivered q85 file stays within the
    // caliber the retriever path has always produced.
    private fun deliverNv21(frame: SeqFrameExtractor.Frame, rotation: Int,
                            maxWidth: Int, file: File): Pair<Int, Int>? {
        val yuv = YuvImage(frame.nv21, ImageFormat.NV21,
            frame.width, frame.height, null)
        val rect = Rect(0, 0, frame.width, frame.height)
        if (rotation == 0 && frame.width <= maxWidth) {
            val ok = FileOutputStream(file).use {
                yuv.compressToJpeg(rect, 85, it)
            }
            if (ok) return frame.width to frame.height
        }
        val baos = ByteArrayOutputStream()
        if (!yuv.compressToJpeg(rect, 95, baos)) return null
        val bytes = baos.toByteArray()
        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: return null
        return finishBitmap(bmp, rotation, maxWidth, file)
    }

    // Rotate + width-guard + write a decoded bitmap, exactly the
    // finishing the retriever path has applied since build16.
    // Returns the delivered dimensions and recycles the bitmap.
    private fun finishBitmap(src: Bitmap, rotation: Int, maxWidth: Int,
                             file: File): Pair<Int, Int> {
        var bmp = src
        if (rotation != 0) {
            val m = Matrix()
            m.postRotate(rotation.toFloat())
            val rotated = Bitmap.createBitmap(
                bmp, 0, 0, bmp.width, bmp.height, m, true)
            if (rotated !== bmp) {
                bmp.recycle()
                bmp = rotated
            }
        }
        // Final caliber guard: after rotation the upright width can
        // still exceed maxWidth (portrait video on the scaled path),
        // so downscale here exactly as the legacy path always did.
        if (bmp.width > maxWidth) {
            val nh = (bmp.height.toDouble() * maxWidth / bmp.width)
                .toInt().coerceAtLeast(2)
            val scaled = Bitmap.createScaledBitmap(bmp, maxWidth, nh, true)
            if (scaled !== bmp) {
                bmp.recycle()
                bmp = scaled
            }
        }
        FileOutputStream(file).use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }
        val dims = bmp.width to bmp.height
        bmp.recycle()
        return dims
    }

    // One frame at [timeUs] from the retriever, OPTION_CLOSEST on
    // every path. API 30+: getScaledFrameAtTime lets the decoder
    // emit the downscaled bitmap directly (target = maxWidth-wide
    // in coded orientation; the caller rotates and applies the
    // final width guard, so the delivered caliber is unchanged).
    // Below API 30, or if the scaled call returns null, the legacy
    // full-size getFrameAtTime runs and the caller downscales in
    // software. (getFramesAtIndex, API 28+, was considered and
    // rejected: it is addressed by frame INDEX, while the Dart
    // sampling plan is in timestamps, and the metadata frame rate
    // needed to map between them is not reliably present.)
    private fun grabFrame(r: MediaMetadataRetriever, timeUs: Long,
                          maxWidth: Int, codedW: Int, codedH: Int): Bitmap? {
        if (android.os.Build.VERSION.SDK_INT >= 30 && codedW > 0 && codedH > 0) {
            val tw: Int
            val th: Int
            if (codedW > maxWidth) {
                tw = maxWidth
                th = (codedH.toDouble() * maxWidth / codedW).toInt()
                    .coerceAtLeast(2)
            } else {
                tw = codedW
                th = codedH
            }
            val scaled = r.getScaledFrameAtTime(
                timeUs, MediaMetadataRetriever.OPTION_CLOSEST, tw, th)
            if (scaled != null) return scaled
        }
        return r.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
    }
}
