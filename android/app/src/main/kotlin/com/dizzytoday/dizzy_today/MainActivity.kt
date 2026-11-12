package com.dizzytoday.dizzy_today

import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

// Route A (2026-11-12): frame extraction for offline iris analysis.
//
// The camera image stream starves while video recording runs, so
// the Dart side analyses the recorded mp4 itself. This channel is
// the only native piece: MediaMetadataRetriever frame grabs.
//   probe(path) -> {durationMs, rotation, width, height}
//   extractFrames(path, timesMs, maxWidth) -> [{file, tMs, width,
//     height}]   (JPEG files in cacheDir; rotation metadata applied
//     and frames downscaled so Dart receives upright bitmaps)
// All work runs on a single background thread; results are posted
// back to the main thread. Frames that come back null are skipped,
// so the returned list can be shorter than timesMs - the Dart side
// treats <10 frames as an extraction failure and says so.
class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dizzy_today/video_frames")
            .setMethodCallHandler { call, result ->
                when (call.method) {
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
                        val maxWidth = call.argument<Int>("maxWidth") ?: 640
                        if (path == null || timesRaw == null) {
                            result.error("bad_args", "path/timesMs missing", null)
                        } else {
                            val times = timesRaw.mapNotNull { (it as? Number)?.toLong() }
                            executor.execute { extract(path, times, maxWidth, result) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun probe(path: String, result: MethodChannel.Result) {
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

    private fun extract(path: String, timesMs: List<Long>, maxWidth: Int,
                        result: MethodChannel.Result) {
        try {
            val r = MediaMetadataRetriever()
            r.setDataSource(path)
            val rotation = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val dir = File(cacheDir, "video_frames")
            dir.deleteRecursively()
            dir.mkdirs()
            val out = ArrayList<Map<String, Any>>()
            for ((i, tMs) in timesMs.withIndex()) {
                var bmp = r.getFrameAtTime(
                    tMs * 1000L, MediaMetadataRetriever.OPTION_CLOSEST) ?: continue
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
                if (bmp.width > maxWidth) {
                    val nh = (bmp.height.toDouble() * maxWidth / bmp.width)
                        .toInt().coerceAtLeast(2)
                    val scaled = Bitmap.createScaledBitmap(bmp, maxWidth, nh, true)
                    if (scaled !== bmp) {
                        bmp.recycle()
                        bmp = scaled
                    }
                }
                val f = File(dir, "f_$i.jpg")
                FileOutputStream(f).use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }
                out.add(mapOf(
                    "file" to f.absolutePath, "tMs" to tMs,
                    "width" to bmp.width, "height" to bmp.height))
                bmp.recycle()
            }
            r.release()
            mainHandler.post { result.success(out) }
        } catch (e: Exception) {
            mainHandler.post { result.error("extract_failed", e.message, null) }
        }
    }
}
