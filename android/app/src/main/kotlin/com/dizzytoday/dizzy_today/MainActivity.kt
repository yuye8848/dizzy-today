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
//   extractFrames(path, timesMs, maxWidth, startIndex, reset)
//     -> [{file, tMs, width, height}]
//     (JPEG files in cacheDir/video_frames, named f_<global index>
//     .jpg where the global index is startIndex + position within
//     timesMs; rotation metadata applied and frames downscaled so
//     Dart receives upright bitmaps of width <= maxWidth)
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
// Decode paths (output caliber identical on all of them: upright,
// width <= maxWidth):
//   API 30+ : getScaledFrameAtTime - the decoder itself produces
//             the <=maxWidth-wide bitmap, skipping the full-size
//             decode + software scale the legacy path pays per
//             frame. (getFramesAtIndex, API 28+, was considered
//             and rejected: it is addressed by frame INDEX, while
//             the Dart sampling plan is in timestamps, and the
//             metadata frame rate needed to map between them is
//             not reliably present.)
//   API <30 : legacy getFrameAtTime(OPTION_CLOSEST) at full size,
//             then rotate + downscale in software, as in build16.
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
                        startIndex: Int, reset: Boolean,
                        result: MethodChannel.Result) {
        try {
            val r = MediaMetadataRetriever()
            r.setDataSource(path)
            val rotation = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            // Coded (pre-rotation) frame size, for the decode-time
            // scaling target on the API 30+ path.
            val codedW = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val codedH = r.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val dir = File(cacheDir, "video_frames")
            if (reset) dir.deleteRecursively()
            dir.mkdirs()
            val out = ArrayList<Map<String, Any>>()
            for ((i, tMs) in timesMs.withIndex()) {
                var bmp = grabFrame(r, tMs * 1000L, maxWidth, codedW, codedH)
                    ?: continue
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
                // Final caliber guard: after rotation the upright
                // width can still exceed maxWidth (portrait video on
                // the scaled path), so downscale here exactly as the
                // legacy path always did after rotating.
                if (bmp.width > maxWidth) {
                    val nh = (bmp.height.toDouble() * maxWidth / bmp.width)
                        .toInt().coerceAtLeast(2)
                    val scaled = Bitmap.createScaledBitmap(bmp, maxWidth, nh, true)
                    if (scaled !== bmp) {
                        bmp.recycle()
                        bmp = scaled
                    }
                }
                val f = File(dir, "f_${startIndex + i}.jpg")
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

    // One frame at [timeUs], OPTION_CLOSEST on every path.
    // API 30+: getScaledFrameAtTime lets the decoder emit the
    // downscaled bitmap directly (target = maxWidth-wide in coded
    // orientation; the caller rotates and applies the final width
    // guard, so the delivered caliber is unchanged). Below API 30,
    // or if the scaled call returns null, the legacy full-size
    // getFrameAtTime runs and the caller downscales in software.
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
