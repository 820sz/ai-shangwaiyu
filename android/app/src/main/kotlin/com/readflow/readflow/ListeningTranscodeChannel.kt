package com.readflow.readflow

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 听力 AI 转写：原生音频转码通道（v2.41，零第三方依赖）。
 *
 * 为什么需要：DeepSeek 官方 ASR 只收 16-bit PCM WAV / Ogg Opus、≤8MiB、≤120s；
 * 播客源基本是 MP3/M4A 长音频（20MB / 17:49）。这里用 MediaExtractor + MediaCodec
 * 在本机解码 → 降混 mono → 线性重采样 16k → 每 ~105s 写一个标准 WAV 文件
 * （16k mono 16-bit，约 3.36MB < 8MiB），Dart 侧逐块送 ASR。
 *
 * 通道：`app/listening_transcode`
 * - transcode {jobId,path,outDir,chunkSeconds} → {ok,chunks:[{path,startSec,durationSec,bytes}],
 *   totalDurationSec,sampleRate,channels,codec} | {ok:false,code,message}
 * - cancel {jobId} → {ok,cancelled}
 *
 * 单线程后台执行；同一时刻只允许一个 job；可取消（尽快停并删半截文件）；
 * 失败一律返回中文人话 code/message，不抛 PlatformException。
 */
object ListeningTranscodeChannel {
    private const val CHANNEL = "app/listening_transcode"
    private const val TARGET_RATE = 16000
    private const val DEFAULT_CHUNK_SECONDS = 105
    private const val MAX_CHUNKS = 80

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val busy = AtomicBoolean(false)
    private val cancelFlag = AtomicBoolean(false)

    @Volatile
    private var currentJobId: String? = null

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "transcode" -> handleTranscode(call, result)
                "cancel" -> handleCancel(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleCancel(call: MethodCall, result: MethodChannel.Result) {
        val jobId = (call.argument<String>("jobId") ?: "").trim()
        val active = currentJobId
        val matched = active != null && (jobId.isEmpty() || jobId == active)
        if (matched) cancelFlag.set(true)
        result.success(mapOf("ok" to true, "cancelled" to matched))
    }

    private fun handleTranscode(call: MethodCall, result: MethodChannel.Result) {
        val path = (call.argument<String>("path") ?: "").trim()
        val outDir = (call.argument<String>("outDir") ?: "").trim()
        val jobId = (call.argument<String>("jobId") ?: "").trim()
            .ifEmpty { "job_" + System.currentTimeMillis() }
        val chunkSeconds = call.argument<Int>("chunkSeconds") ?: DEFAULT_CHUNK_SECONDS
        if (path.isEmpty() || outDir.isEmpty()) {
            result.success(failMap(jobId, "io_error", "转码参数不完整"))
            return
        }
        if (!busy.compareAndSet(false, true)) {
            result.success(failMap(jobId, "busy", "上一段音频还在转码，稍等一下"))
            return
        }
        currentJobId = jobId
        cancelFlag.set(false)
        executor.execute {
            val outcome: Map<String, Any?> = try {
                transcodeInternal(path, outDir, jobId, chunkSeconds)
            } catch (t: Throwable) {
                failMap(jobId, "decode_failed", "这集音频转码失败：" + (t.message ?: "未知错误"))
            } finally {
                currentJobId = null
                cancelFlag.set(false)
                busy.set(false)
            }
            mainHandler.post { result.success(outcome) }
        }
    }

    private fun failMap(jobId: String, code: String, message: String): Map<String, Any?> =
        mapOf("ok" to false, "jobId" to jobId, "code" to code, "message" to message)

    private fun safePrefix(jobId: String): String =
        jobId.replace(Regex("[^A-Za-z0-9_-]"), "_").take(48)

    private fun cleanupPrefix(outDir: File, prefix: String) {
        try {
            outDir.listFiles()?.forEach { f ->
                val name = f.name
                if (name.startsWith("${prefix}_chunk_") || name.startsWith("${prefix}_pcm_")) {
                    try { f.delete() } catch (_: Exception) {}
                }
            }
        } catch (_: Exception) {}
    }

    private fun transcodeInternal(
        inputPath: String,
        outDirPath: String,
        jobId: String,
        chunkSecondsArg: Int,
    ): Map<String, Any?> {
        val input = File(inputPath)
        if (!input.exists() || !input.isFile || input.length() <= 0L) {
            return failMap(jobId, "io_error", "音频文件不存在或为空")
        }
        val outDir = File(outDirPath)
        if (!outDir.exists() && !outDir.mkdirs()) {
            return failMap(jobId, "io_error", "创建转码目录失败")
        }
        val prefix = safePrefix(jobId)
        cleanupPrefix(outDir, prefix)
        val chunkSeconds = chunkSecondsArg.coerceIn(30, 115)
        val writer = WavChunkWriter(outDir, prefix, chunkSeconds * TARGET_RATE)

        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(inputPath)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) {
                return failMap(jobId, "no_audio_track", "这个文件里没有音频轨")
            }
            val mime = format.getString(MediaFormat.KEY_MIME) ?: ""
            extractor.selectTrack(trackIndex)
            codec = try {
                MediaCodec.createDecoderByType(mime)
            } catch (e: Exception) {
                null
            }
            if (codec == null) {
                return failMap(jobId, "unsupported_format", "这台设备没有 $mime 解码器")
            }
            try {
                codec.configure(format, null, null, 0)
                codec.start()
            } catch (e: Exception) {
                return failMap(jobId, "unsupported_format", "这台设备解不了这种音频（$mime）")
            }

            var srcRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE, 44100).coerceAtLeast(8000)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT, 1).coerceAtLeast(1)
            var encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING))
                format.getInteger(MediaFormat.KEY_PCM_ENCODING) else AudioFormat.ENCODING_PCM_16BIT
            var resampler = LinearResampler(srcRate, TARGET_RATE)
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var idleTicks = 0

            while (!outputDone) {
                if (cancelFlag.get()) {
                    writer.abort()
                    return failMap(jobId, "cancelled", "已取消")
                }
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val ib = codec.getInputBuffer(inIdx)
                        if (ib == null) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            val sampleSize = extractor.readSampleData(ib, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, sampleSize, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(info, 10_000)
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val of = codec.outputFormat
                    srcRate = of.getInteger(MediaFormat.KEY_SAMPLE_RATE, srcRate).coerceAtLeast(8000)
                    channels = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT, channels).coerceAtLeast(1)
                    if (of.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                        encoding = of.getInteger(MediaFormat.KEY_PCM_ENCODING)
                    }
                    resampler = LinearResampler(srcRate, TARGET_RATE)
                } else if (outIdx >= 0) {
                    idleTicks = 0
                    val ob = codec.getOutputBuffer(outIdx)
                    if (ob != null && info.size > 0) {
                        val bytes = ByteArray(info.size)
                        ob.position(info.offset)
                        ob.limit(info.offset + info.size)
                        ob.get(bytes)
                        val supported = encoding == AudioFormat.ENCODING_PCM_16BIT ||
                            encoding == AudioFormat.ENCODING_PCM_FLOAT ||
                            encoding == AudioFormat.ENCODING_PCM_8BIT
                        if (!supported) {
                            writer.abort()
                            return failMap(
                                jobId,
                                "unsupported_format",
                                "这台设备解码出的 PCM 格式不支持（$encoding）",
                            )
                        }
                        val mono = pcmToMono(bytes, channels, encoding)
                        resampler.process(mono, mono.size) { s -> writer.addSample(s) }
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        outputDone = true
                    }
                } else if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    idleTicks++
                    if (inputDone && idleTicks > 400) {
                        // 解码器迟迟不吐 EOS：已解出的样本照常收尾（没有样本则下方报 empty_audio）
                        break
                    }
                }
            }

            writer.closeAll()
            if (writer.chunks.isEmpty()) {
                writer.abort()
                return failMap(jobId, "empty_audio", "这集音频没解出声音（可能没有音频轨）")
            }
            return mapOf(
                "ok" to true,
                "jobId" to jobId,
                "chunks" to writer.chunks,
                "totalDurationSec" to writer.totalSamples.toDouble() / TARGET_RATE,
                "sampleRate" to TARGET_RATE,
                "channels" to 1,
                "codec" to mime,
            )
        } catch (t: Throwable) {
            try {
                writer.abort()
            } catch (_: Exception) {}
            return failMap(jobId, "decode_failed", "这集音频转码失败：" + (t.message ?: "未知错误"))
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    /** 16-bit/float/8-bit PCM 多声道 → mono float（-1..1）；双声道取平均（降混）。 */
    private fun pcmToMono(bytes: ByteArray, channels: Int, encoding: Int): FloatArray {
        val bytesPer = when (encoding) {
            AudioFormat.ENCODING_PCM_FLOAT -> 4
            AudioFormat.ENCODING_PCM_8BIT -> 1
            else -> 2
        }
        val frameBytes = bytesPer * channels
        val frames = bytes.size / frameBytes
        val out = FloatArray(frames)
        val buf = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        for (f in 0 until frames) {
            var sum = 0f
            for (c in 0 until channels) {
                val v = when (encoding) {
                    AudioFormat.ENCODING_PCM_FLOAT -> buf.getFloat()
                    AudioFormat.ENCODING_PCM_8BIT -> ((buf.get().toInt() and 0xFF) - 128) / 128f
                    else -> buf.getShort() / 32768f
                }
                sum += v
            }
            out[f] = sum / channels
        }
        return out
    }
}

/** 线性插值重采样（跨 buffer 保留一个样本与小数相位）。 */
private class LinearResampler(private val srcRate: Int, private val dstRate: Int) {
    private val step: Double = srcRate.toDouble() / dstRate.toDouble()
    private var pos: Double = 0.0
    private var hasLast = false
    private var lastSample = 0f

    fun process(src: FloatArray, size: Int, sink: (Float) -> Unit) {
        if (size <= 0) return
        val buf = FloatArray(if (hasLast) size + 1 else size)
        var off = 0
        if (hasLast) {
            buf[0] = lastSample
            off = 1
        }
        System.arraycopy(src, 0, buf, off, size)
        var p = pos
        val limit = buf.size - 1.0
        while (p < limit) {
            val i = p.toInt()
            val frac = (p - i).toFloat()
            val a = buf[i]
            val b = buf[i + 1]
            sink(a + (b - a) * frac)
            p += step
        }
        lastSample = buf[buf.size - 1]
        hasLast = true
        pos = if (p - limit < 0) 0.0 else p - limit
    }
}

/**
 * 把 16k mono 16-bit PCM 写成 ≤ chunkTargetSamples 的 WAV 分块（44B 标准头）。
 * 先写 .pcm 临时文件，收尾时加头拷成 .wav 并删 .pcm；取消/失败 abort 清掉本次产物。
 */
private class WavChunkWriter(
    private val outDir: File,
    private val prefix: String,
    private val chunkTargetSamples: Int,
) {
    val chunks = ArrayList<Map<String, Any?>>()
    var totalSamples: Long = 0L
        private set
    private var chunkIndex = 0
    private var chunkStartSample: Long = 0L
    private var chunkSamples = 0
    private var pcmFile: File? = null
    private var pcmOut: BufferedOutputStream? = null
    private val out = ByteArray(2)

    private fun ensureOpen() {
        if (pcmOut != null) return
        val f = File(outDir, String.format(Locale.US, "%s_pcm_%03d.pcm", prefix, chunkIndex))
        pcmFile = f
        pcmOut = BufferedOutputStream(FileOutputStream(f), 64 * 1024)
    }

    fun addSample(sample: Float) {
        ensureOpen()
        val v = (sample.coerceIn(-1f, 1f) * 32767f).toInt()
        out[0] = (v and 0xFF).toByte()
        out[1] = ((v shr 8) and 0xFF).toByte()
        pcmOut!!.write(out, 0, 2)
        chunkSamples++
        totalSamples++
        if (chunkSamples >= chunkTargetSamples) finishChunk()
    }

    private fun finishChunk() {
        val pcm = pcmFile
        val o = pcmOut
        pcmOut = null
        pcmFile = null
        try {
            o?.flush()
            o?.close()
        } catch (_: Exception) {}
        if (pcm == null || !pcm.exists() || chunkSamples <= 0) {
            try { pcm?.delete() } catch (_: Exception) {}
            return
        }
        val dataBytes = chunkSamples * 2
        val wav = File(outDir, String.format(Locale.US, "%s_chunk_%03d.wav", prefix, chunkIndex))
        var ok = false
        try {
            BufferedOutputStream(FileOutputStream(wav), 64 * 1024).use { w ->
                w.write(wavHeader(dataBytes))
                BufferedInputStream(FileInputStream(pcm), 64 * 1024).use { input ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        w.write(buf, 0, n)
                    }
                }
            }
            ok = true
        } catch (_: Exception) {
            ok = false
        }
        try { pcm.delete() } catch (_: Exception) {}
        if (ok && wav.exists()) {
            chunks.add(
                mapOf(
                    "path" to wav.absolutePath,
                    "startSec" to chunkStartSample.toDouble() / 16000.0,
                    "durationSec" to chunkSamples.toDouble() / 16000.0,
                    "bytes" to wav.length(),
                ),
            )
        } else {
            try { wav.delete() } catch (_: Exception) {}
        }
        chunkStartSample += chunkSamples
        chunkSamples = 0
        chunkIndex++
    }

    fun closeAll() {
        finishChunk()
    }

    /** 取消/失败：关掉并删半截 + 已写出的本次分块。 */
    fun abort() {
        try { pcmOut?.close() } catch (_: Exception) {}
        pcmOut = null
        try { pcmFile?.delete() } catch (_: Exception) {}
        pcmFile = null
        for (c in chunks) {
            val p = c["path"] as? String ?: continue
            try { File(p).delete() } catch (_: Exception) {}
        }
        chunks.clear()
        try {
            outDir.listFiles()?.forEach { f ->
                val n = f.name
                if (n.startsWith("${prefix}_chunk_") || n.startsWith("${prefix}_pcm_")) {
                    try { f.delete() } catch (_: Exception) {}
                }
            }
        } catch (_: Exception) {}
    }

    private fun wavHeader(dataBytes: Int): ByteArray {
        val h = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        h.put("RIFF".toByteArray(Charsets.US_ASCII))
        h.putInt(36 + dataBytes)
        h.put("WAVE".toByteArray(Charsets.US_ASCII))
        h.put("fmt ".toByteArray(Charsets.US_ASCII))
        h.putInt(16)
        h.putShort(1) // PCM
        h.putShort(1) // mono
        h.putInt(16000)
        h.putInt(16000 * 2)
        h.putShort(2)
        h.putShort(16)
        h.put("data".toByteArray(Charsets.US_ASCII))
        h.putInt(dataBytes)
        return h.array()
    }
}
