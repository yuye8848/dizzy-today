package com.dizzytoday.dizzy_today

import android.graphics.ImageFormat
import android.graphics.Rect
import android.media.Image
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.nio.ByteBuffer

// Build22 (2026-11-22): sequential MediaCodec frame extraction.
//
// Why: the retriever path (build16-21) pays a random-access seek
// per frame - MediaMetadataRetriever keeps no decode state, so
// every getScaledFrameAtTime(OPTION_CLOSEST) re-locates the
// nearest keyframe and decodes forward to the target. On the
// user's phone that measured ~460 ms/frame (build21, 13:04
// baseline: 390 of 643 frames in the 180 s budget, inference
// never started). A sequential decoder decodes every source frame
// exactly once and hands over the frames whose PTS brackets each
// requested timestamp, which is the same closest-frame semantics
// OPTION_CLOSEST promises, without re-decoding the GOP per grab.
//
// Contract with the caller (MainActivity): frameAt() returns the
// decoded frame CLOSEST to the target (ties go to the earlier
// frame), as NV21 bytes plus coded dimensions and PTS. Targets
// must be non-decreasing across calls (the Dart sampling plan is
// monotonic). Any decode-side failure raises SeqException and the
// caller falls back to the retriever for the rest of the pass -
// nothing here degrades silently.
class SeqFrameExtractor {

    class SeqException(message: String, cause: Throwable? = null) :
        Exception(message, cause)

    class Frame(val nv21: ByteArray, val width: Int, val height: Int,
                val ptsUs: Long)

    private var extractor: MediaExtractor? = null
    private var codec: MediaCodec? = null
    private var inputDone = false
    private var eos = false

    // One decoded frame of lookahead: the first frame past the
    // last served target, kept so the next target can still pick
    // the earlier frame when it lands closer to it.
    private var lookahead: Frame? = null
    // The most recently served frame; a later target can legitimately
    // be closest to it again (dense targets near a sparse stream).
    private var lastServed: Frame? = null
    private var lastDecoded: Frame? = null

    fun open(path: String) {
        close()
        try {
            val ex = MediaExtractor()
            ex.setDataSource(path)
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME)
                if (mime != null && mime.startsWith("video/")) {
                    track = i
                    format = f
                    break
                }
            }
            if (track < 0 || format == null) {
                throw SeqException("no video track in $path")
            }
            ex.selectTrack(track)
            val mime = format.getString(MediaFormat.KEY_MIME)
                ?: throw SeqException("video track has no mime")
            val c = MediaCodec.createDecoderByType(mime)
            c.configure(format, null, null, 0)
            c.start()
            extractor = ex
            codec = c
        } catch (e: SeqException) {
            close()
            throw e
        } catch (e: Exception) {
            close()
            throw SeqException("sequential decoder setup failed: ${e.message}", e)
        }
    }

    // The decoded frame closest to [targetUs]. Returns null only
    // when the stream produced no frames at all. Past end-of-stream
    // the final frame is the closest one there is, so it is served
    // again - the same answer the retriever gives out of range.
    fun frameAt(targetUs: Long): Frame? {
        if (codec == null) throw SeqException("frameAt before open")
        var prev = lastServed
        while (true) {
            val f = lookahead ?: nextDecoded()
            if (f == null) {
                // End of stream: the best remaining candidate is
                // the newest frame older than the target, else the
                // last frame decoded at all.
                val best = prev ?: lastDecoded
                if (best != null) lastServed = best
                return best
            }
            if (f.ptsUs < targetUs) {
                // Strictly older than the target: a better "prev"
                // candidate than anything seen before it.
                prev = f
                lookahead = null
                continue
            }
            // f is the first frame at or past the target.
            val chosen = when {
                prev == null -> f
                targetUs - prev.ptsUs <= f.ptsUs - targetUs -> prev
                else -> f
            }
            if (chosen === f) {
                lookahead = null
            } else {
                lookahead = f
            }
            lastServed = chosen
            return chosen
        }
    }

    // Pump the codec until one more decoded frame is available;
    // null at end of stream. Every source frame is decoded exactly
    // once, in stream order.
    private fun nextDecoded(): Frame? {
        val c = codec ?: throw SeqException("nextDecoded before open")
        val ex = extractor ?: throw SeqException("nextDecoded before open")
        if (eos) return null
        var stall = 0
        while (true) {
            if (!inputDone) {
                val inIdx = try {
                    c.dequeueInputBuffer(DEQUEUE_TIMEOUT_US)
                } catch (e: Exception) {
                    throw SeqException("dequeueInputBuffer: ${e.message}", e)
                }
                if (inIdx >= 0) {
                    val buf = c.getInputBuffer(inIdx)
                        ?: throw SeqException("getInputBuffer returned null")
                    buf.clear()
                    val size = try {
                        ex.readSampleData(buf, 0)
                    } catch (e: Exception) {
                        throw SeqException("readSampleData: ${e.message}", e)
                    }
                    if (size < 0) {
                        c.queueInputBuffer(inIdx, 0, 0, 0,
                            MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        val pts = ex.sampleTime
                        c.queueInputBuffer(inIdx, 0, size, pts, 0)
                        ex.advance()
                    }
                    stall = 0
                }
            }
            val info = MediaCodec.BufferInfo()
            val outIdx = try {
                c.dequeueOutputBuffer(info, DEQUEUE_TIMEOUT_US)
            } catch (e: Exception) {
                throw SeqException("dequeueOutputBuffer: ${e.message}", e)
            }
            when {
                outIdx >= 0 -> {
                    val isEos = (info.flags and
                        MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    var frame: Frame? = null
                    if (info.size > 0) {
                        val img = try {
                            c.getOutputImage(outIdx)
                        } catch (e: Exception) {
                            c.releaseOutputBuffer(outIdx, false)
                            throw SeqException(
                                "getOutputImage: ${e.message}", e)
                        }
                        if (img == null) {
                            c.releaseOutputBuffer(outIdx, false)
                            throw SeqException(
                                "decoder produced no image for a frame")
                        }
                        try {
                            frame = Frame(imageToNv21(img),
                                img.cropRect.width(), img.cropRect.height(),
                                info.presentationTimeUs)
                        } finally {
                            img.close()
                        }
                    }
                    c.releaseOutputBuffer(outIdx, false)
                    if (isEos) eos = true
                    if (frame != null) {
                        lastDecoded = frame
                        return frame
                    }
                    if (isEos) return null
                    stall = 0
                }
                outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    // Dimensions are read from each output Image, so a
                    // format change needs no bookkeeping here.
                    stall = 0
                }
                else -> {
                    // INFO_TRY_AGAIN_LATER. With the input exhausted
                    // and no EOS flag ever arriving this would spin
                    // forever; call it a decode failure instead and
                    // let the caller fall back.
                    if (++stall > STALL_LIMIT) {
                        throw SeqException(
                            "decoder made no progress for $STALL_LIMIT waits")
                    }
                }
            }
        }
    }

    fun close() {
        try {
            codec?.stop()
        } catch (_: Exception) {
        }
        try {
            codec?.release()
        } catch (_: Exception) {
        }
        try {
            extractor?.release()
        } catch (_: Exception) {
        }
        codec = null
        extractor = null
        inputDone = false
        eos = false
        lookahead = null
        lastServed = null
        lastDecoded = null
    }

    // YUV_420_888 -> NV21, honouring crop rect and plane strides
    // (decoder output is usually semi-planar with pixelStride 2 on
    // chroma, but nothing guarantees it). Dimensions are forced
    // even, as NV21 subsampling requires.
    private fun imageToNv21(image: Image): ByteArray {
        if (image.format != ImageFormat.YUV_420_888) {
            throw SeqException(
                "decoder image format ${image.format}, expected YUV_420_888")
        }
        val rect: Rect = image.cropRect
        val w = rect.width() and 1.inv()
        val h = rect.height() and 1.inv()
        val out = ByteArray(w * h + w * h / 2)
        val planes = image.planes
        // Luma.
        val yBuf: ByteBuffer = planes[0].buffer
        val yRow = planes[0].rowStride
        val yPix = planes[0].pixelStride
        var pos = 0
        for (row in 0 until h) {
            val base = (rect.top + row) * yRow + rect.left * yPix
            if (yPix == 1) {
                yBuf.position(base)
                yBuf.get(out, pos, w)
                pos += w
            } else {
                for (col in 0 until w) {
                    out[pos++] = yBuf.get(base + col * yPix)
                }
            }
        }
        // Chroma, interleaved V-then-U (NV21). Chroma sample (cx, cy)
        // covers the 2x2 luma block at (2cx, 2cy).
        val uBuf: ByteBuffer = planes[1].buffer
        val vBuf: ByteBuffer = planes[2].buffer
        val uRow = planes[1].rowStride
        val uPix = planes[1].pixelStride
        val vRow = planes[2].rowStride
        val vPix = planes[2].pixelStride
        val cLeft = rect.left / 2
        val cTop = rect.top / 2
        for (cy in 0 until h / 2) {
            val uBase = (cTop + cy) * uRow + cLeft * uPix
            val vBase = (cTop + cy) * vRow + cLeft * vPix
            for (cx in 0 until w / 2) {
                out[pos++] = vBuf.get(vBase + cx * vPix)
                out[pos++] = uBuf.get(uBase + cx * uPix)
            }
        }
        return out
    }

    companion object {
        private const val DEQUEUE_TIMEOUT_US = 10_000L
        private const val STALL_LIMIT = 500 // ~5 s of 10 ms waits
    }
}
