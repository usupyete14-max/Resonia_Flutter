package com.resonia.studio

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.os.Build
import android.view.Surface
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.Executors

/**
 * Hardware-accelerated H.264 + AAC MP4 exporter using MediaCodec Surface Input + OpenGL ES 2.0.
 * Streams RGBA frames directly to GPU encoder surface with deterministic constant-frame-rate PTS,
 * avoiding temp JPEG I/O, base64 overhead, and software YUV conversion bottlenecks.
 */
class HardwareVideoExporter(
    private val width: Int,
    private val height: Int,
    private val fps: Int,
    private val bitrate: Int,
    private val sampleRate: Int,
    private val channels: Int,
    private val pcmFile: File?,
    private val outMp4: File
) {
    private data class PendingPacket(val isVideo: Boolean, val data: ByteArray, val info: MediaCodec.BufferInfo)

    private val executor = Executors.newSingleThreadExecutor()

    private var vEnc: MediaCodec? = null
    private var aEnc: MediaCodec? = null
    private var muxer: MediaMuxer? = null
    private var inputSurface: Surface? = null
    private var pcmIn: FileInputStream? = null

    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var program = 0
    private var texId = 0
    private var texInitialized = false
    private var posLoc = 0
    private var texLoc = 0
    private var samplerLoc = 0
    private var quadBuf: FloatBuffer? = null
    private var frameBuf: ByteBuffer? = null

    private var vTrack = -1
    private var aTrack = -1
    private var muxerStarted = false
    private var hasAudio = false
    private var pcmEofReached = false
    private var aInDone = false
    private var vDone = false
    private var aDone = false
    private var pcmBytesSent = 0L
    private var bytesPerFrame = 4
    private var pcmBuf = ByteArray(8192)
    private var lastV = -1L
    private var lastA = -1L
    private val pending = ArrayList<PendingPacket>()

    @Volatile
    var cancelled = false

    fun begin() {
        val future = executor.submit<Unit> {
            initPipeline()
        }
        future.get()
    }

    fun pushFrame(frameIndex: Int, rgba: ByteArray) {
        if (cancelled) throw IllegalStateException("Dibatalkan")
        val future = executor.submit<Unit> {
            if (cancelled) throw IllegalStateException("Dibatalkan")
            renderFrameToSurface(frameIndex, rgba)
            drainVideo(endOfStream = false)
            if (hasAudio && !aDone) {
                pumpAudioSteps(maxChunks = 4, allowEos = false)
            }
            tryStartMuxer()
        }
        future.get()
    }

    fun finish(): Long {
        val future = executor.submit<Long> {
            if (cancelled) throw IllegalStateException("Dibatalkan")
            vEnc?.signalEndOfInputStream()
            val deadline = System.currentTimeMillis() + 60_000L
            while (!vDone || !aDone) {
                if (cancelled) throw IllegalStateException("Dibatalkan")
                if (System.currentTimeMillis() > deadline) {
                    throw IllegalStateException("Encoder timeout")
                }
                val p1 = if (!vDone) drainVideo(endOfStream = true) else false
                val p2 = if (hasAudio && !aDone) pumpAudioSteps(maxChunks = 16, allowEos = true) else false
                tryStartMuxer()
                if (!p1 && !p2) {
                    Thread.sleep(2)
                }
            }
            if (!muxerStarted) throw IllegalStateException("Muxer tidak pernah dimulai")
            muxer?.stop()
            outMp4.length()
        }
        return future.get()
    }

    fun release() {
        try {
            executor.submit {
                releaseInternal()
            }.get()
        } catch (_: Exception) {
            releaseInternal()
        } finally {
            executor.shutdownNow()
        }
    }

    private fun initPipeline() {
        val w = if (width % 2 == 0) width else width - 1
        val h = if (height % 2 == 0) height else height - 1
        hasAudio = pcmFile != null && pcmFile.exists() && pcmFile.length() > 0
        aInDone = !hasAudio
        aDone = !hasAudio
        bytesPerFrame = channels * 2
        val bufCap = 8192 - (8192 % bytesPerFrame)
        pcmBuf = ByteArray(bufCap)

        vEnc = createVideoSurfaceEncoder(w, h, fps, bitrate)
        inputSurface = vEnc!!.createInputSurface()
        vEnc!!.start()

        initEglAndGl(inputSurface!!, w, h)

        if (hasAudio) {
            aEnc = createAudioEncoder(sampleRate, channels)
            pcmIn = FileInputStream(pcmFile!!)
        }

        muxer = MediaMuxer(outMp4.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

        if (hasAudio) {
            // Prime audio encoder so audio format is ready quickly
            for (i in 0 until 8) {
                if (aTrack >= 0) break
                pumpAudioSteps(maxChunks = 2, allowEos = false)
                Thread.sleep(2)
            }
        }
    }

    private fun createAudioEncoder(sr: Int, ch: Int): MediaCodec {
        var lastErr: Exception? = null
        val bitrates = intArrayOf(192_000, 128_000, 96_000)
        for (br in bitrates) {
            var enc: MediaCodec? = null
            try {
                val af = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sr, ch)
                af.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                af.setInteger(MediaFormat.KEY_BIT_RATE, br)
                af.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
                enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
                enc.configure(af, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                enc.start()
                return enc
            } catch (e: Exception) {
                lastErr = e
                try { enc?.release() } catch (_: Exception) {}
            }
        }
        throw IllegalStateException("Encoder AAC gagal dikonfigurasi: ${lastErr?.message}")
    }

    private fun createVideoSurfaceEncoder(w: Int, h: Int, fps: Int, bitrate: Int): MediaCodec {
        var lastErr: Exception? = null
        val profiles = intArrayOf(
            MediaCodecInfo.CodecProfileLevel.AVCProfileHigh,
            MediaCodecInfo.CodecProfileLevel.AVCProfileMain,
            MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline,
            -1,
            -2 // bare compatibility fallback without color tags
        )
        for (prof in profiles) {
            var enc: MediaCodec? = null
            try {
                val f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h)
                f.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                f.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                f.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                if (prof != -2 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    f.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
                    f.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                    f.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
                }
                if (prof > 0) {
                    f.setInteger(MediaFormat.KEY_PROFILE, prof)
                    f.setInteger(MediaFormat.KEY_LEVEL, avcLevelFor(w, h, fps))
                }
                enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                enc.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                return enc
            } catch (e: Exception) {
                lastErr = e
                try { enc?.release() } catch (_: Exception) {}
            }
        }
        throw IllegalStateException("Encoder H.264 gagal dikonfigurasi: ${lastErr?.message}")
    }

    private fun avcLevelFor(w: Int, h: Int, fps: Int): Int {
        val mbs = ((w + 15) / 16).toLong() * ((h + 15) / 16).toLong()
        val mbps = mbs * fps
        if (mbs <= 3600 && mbps <= 108000) return MediaCodecInfo.CodecProfileLevel.AVCLevel31
        if (mbs <= 8192 && mbps <= 245760) return MediaCodecInfo.CodecProfileLevel.AVCLevel4
        if (mbs <= 8704 && mbps <= 522240) return MediaCodecInfo.CodecProfileLevel.AVCLevel42
        return MediaCodecInfo.CodecProfileLevel.AVCLevel51
    }

    private fun initEglAndGl(surface: Surface, w: Int, h: Int) {
        eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val ver = IntArray(2)
        EGL14.eglInitialize(eglDisplay, ver, 0, ver, 1)
        val attribList = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            0x3142, 1, // EGL_RECORDABLE_ANDROID
            EGL14.EGL_NONE
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val numConfigs = IntArray(1)
        EGL14.eglChooseConfig(eglDisplay, attribList, 0, configs, 0, 1, numConfigs, 0)
        if (numConfigs[0] <= 0 || configs[0] == null) {
            val fallbackAttribs = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_NONE
            )
            EGL14.eglChooseConfig(eglDisplay, fallbackAttribs, 0, configs, 0, 1, numConfigs, 0)
        }
        val cfg = configs[0] ?: throw IllegalStateException("EGL config GPU tidak tersedia")
        val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
        eglContext = EGL14.eglCreateContext(eglDisplay, cfg, EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
        val surfAttribs = intArrayOf(EGL14.EGL_NONE)
        eglSurface = EGL14.eglCreateWindowSurface(eglDisplay, cfg, surface, surfAttribs, 0)
        EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)

        GLES20.glViewport(0, 0, w, h)
        val vsSrc = """
            attribute vec2 aPos;
            attribute vec2 aTex;
            varying vec2 vTex;
            void main() {
                gl_Position = vec4(aPos, 0.0, 1.0);
                vTex = aTex;
            }
        """.trimIndent()
        val fsSrc = """
            precision mediump float;
            varying vec2 vTex;
            uniform sampler2D uTex;
            void main() {
                gl_FragColor = texture2D(uTex, vTex);
            }
        """.trimIndent()
        val vs = compileShader(GLES20.GL_VERTEX_SHADER, vsSrc)
        val fs = compileShader(GLES20.GL_FRAGMENT_SHADER, fsSrc)
        program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, vs)
        GLES20.glAttachShader(program, fs)
        GLES20.glLinkProgram(program)
        GLES20.glDeleteShader(vs)
        GLES20.glDeleteShader(fs)

        posLoc = GLES20.glGetAttribLocation(program, "aPos")
        texLoc = GLES20.glGetAttribLocation(program, "aTex")
        samplerLoc = GLES20.glGetUniformLocation(program, "uTex")

        // Top-down RGBA -> upright GL quad: y=-1 maps to t=1, y=+1 maps to t=0
        val quad = floatArrayOf(
            -1f, -1f, 0f, 1f,
             1f, -1f, 1f, 1f,
            -1f,  1f, 0f, 0f,
             1f,  1f, 1f, 0f
        )
        quadBuf = ByteBuffer.allocateDirect(quad.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
            put(quad)
            position(0)
        }

        val tids = IntArray(1)
        GLES20.glGenTextures(1, tids, 0)
        texId = tids[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texId)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        texInitialized = false
    }

    private fun compileShader(type: Int, src: String): Int {
        val sh = GLES20.glCreateShader(type)
        GLES20.glShaderSource(sh, src)
        GLES20.glCompileShader(sh)
        return sh
    }

    private fun renderFrameToSurface(frameIndex: Int, rgba: ByteArray) {
        EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        val w = if (width % 2 == 0) width else width - 1
        val h = if (height % 2 == 0) height else height - 1
        val expected = w * h * 4
        var buf = frameBuf
        if (buf == null || buf.capacity() < expected) {
            buf = ByteBuffer.allocateDirect(expected).order(ByteOrder.nativeOrder())
            frameBuf = buf
        }
        buf.clear()
        buf.put(rgba, 0, minOf(rgba.size, expected))
        buf.position(0)

        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texId)
        if (!texInitialized) {
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, h, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buf)
            texInitialized = true
        } else {
            GLES20.glTexSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, w, h, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buf)
        }

        GLES20.glUseProgram(program)
        val qb = quadBuf!!
        qb.position(0)
        GLES20.glEnableVertexAttribArray(posLoc)
        GLES20.glVertexAttribPointer(posLoc, 2, GLES20.GL_FLOAT, false, 16, qb)
        qb.position(2)
        GLES20.glEnableVertexAttribArray(texLoc)
        GLES20.glVertexAttribPointer(texLoc, 2, GLES20.GL_FLOAT, false, 16, qb)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glUniform1i(samplerLoc, 0)

        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

        val ptsNs = (frameIndex.toLong() * 1_000_000_000L) / fps.toLong()
        EGLExt.eglPresentationTimeANDROID(eglDisplay, eglSurface, ptsNs)
        EGL14.eglSwapBuffers(eglDisplay, eglSurface)
    }

    private fun drainVideo(endOfStream: Boolean): Boolean {
        val enc = vEnc ?: return false
        val mx = muxer ?: return false
        val info = MediaCodec.BufferInfo()
        var progressed = false
        while (!vDone) {
            val outIdx = enc.dequeueOutputBuffer(info, if (endOfStream) 2000 else 0)
            if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                break
            } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                if (vTrack < 0) vTrack = mx.addTrack(enc.outputFormat)
                tryStartMuxer()
                progressed = true
            } else if (outIdx >= 0) {
                val ob = enc.getOutputBuffer(outIdx)
                if (ob != null && info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                    val d = ByteArray(info.size)
                    ob.position(info.offset)
                    ob.limit(info.offset + info.size)
                    ob.get(d)
                    val bi = MediaCodec.BufferInfo()
                    val pts = maxOf(info.presentationTimeUs, lastV + 1)
                    lastV = pts
                    bi.set(0, d.size, pts, info.flags)
                    if (muxerStarted) {
                        mx.writeSampleData(vTrack, ByteBuffer.wrap(d), bi)
                    } else {
                        pending.add(PendingPacket(true, d, bi))
                    }
                }
                enc.releaseOutputBuffer(outIdx, false)
                progressed = true
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                    vDone = true
                    break
                }
            }
        }
        return progressed
    }

    private fun pumpAudioSteps(maxChunks: Int, allowEos: Boolean): Boolean {
        val enc = aEnc ?: return false
        val mx = muxer ?: return false
        val pin = pcmIn ?: return false
        var progressed = false
        var step = 0
        val info = MediaCodec.BufferInfo()

        while (step < maxChunks && !aDone) {
            step++
            if (!aInDone && (allowEos || aTrack < 0 || muxerStarted)) {
                if (pcmEofReached && !allowEos) {
                    // Wait until video finishes before sending audio EOS
                } else {
                    val inIdx = enc.dequeueInputBuffer(0)
                    if (inIdx >= 0) {
                        val ib = enc.getInputBuffer(inIdx)!!
                        ib.clear()
                        var want = minOf(pcmBuf.size, ib.capacity())
                        want -= want % bytesPerFrame
                        val n = if (pcmEofReached) -1 else pin.read(pcmBuf, 0, want)
                        val pts = (pcmBytesSent / bytesPerFrame) * 1_000_000L / sampleRate
                        if (n > 0) {
                            val aligned = n - (n % bytesPerFrame)
                            ib.put(pcmBuf, 0, aligned)
                            enc.queueInputBuffer(inIdx, 0, aligned, pts, 0)
                            pcmBytesSent += aligned
                            progressed = true
                        } else {
                            pcmEofReached = true
                            enc.queueInputBuffer(inIdx, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            aInDone = true
                            progressed = true
                        }
                    }
                }
            }

            while (!aDone) {
                val outIdx = enc.dequeueOutputBuffer(info, 0)
                if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) break
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    if (aTrack < 0) aTrack = mx.addTrack(enc.outputFormat)
                    tryStartMuxer()
                    progressed = true
                } else if (outIdx >= 0) {
                    val ob = enc.getOutputBuffer(outIdx)
                    if (ob != null && info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                        val d = ByteArray(info.size)
                        ob.position(info.offset)
                        ob.limit(info.offset + info.size)
                        ob.get(d)
                        val bi = MediaCodec.BufferInfo()
                        val pts = maxOf(info.presentationTimeUs, lastA + 1)
                        lastA = pts
                        bi.set(0, d.size, pts, info.flags)
                        if (muxerStarted) {
                            mx.writeSampleData(aTrack, ByteBuffer.wrap(d), bi)
                        } else {
                            pending.add(PendingPacket(false, d, bi))
                        }
                    }
                    enc.releaseOutputBuffer(outIdx, false)
                    progressed = true
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        aDone = true
                        break
                    }
                }
            }
        }
        return progressed
    }

    private fun tryStartMuxer() {
        if (muxerStarted) return
        val mx = muxer ?: return
        if (vTrack >= 0 && (aTrack >= 0 || !hasAudio)) {
            mx.start()
            muxerStarted = true
            for (p in pending) {
                mx.writeSampleData(if (p.isVideo) vTrack else aTrack, ByteBuffer.wrap(p.data), p.info)
            }
            pending.clear()
        }
    }

    private fun releaseInternal() {
        try { pcmIn?.close() } catch (_: Exception) {}
        pcmIn = null
        try { vEnc?.stop() } catch (_: Exception) {}
        try { vEnc?.release() } catch (_: Exception) {}
        vEnc = null
        try { aEnc?.stop() } catch (_: Exception) {}
        try { aEnc?.release() } catch (_: Exception) {}
        aEnc = null
        try { muxer?.release() } catch (_: Exception) {}
        muxer = null

        if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
            try { EGL14.eglMakeCurrent(eglDisplay, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT) } catch (_: Exception) {}
            if (eglSurface != EGL14.EGL_NO_SURFACE) try { EGL14.eglDestroySurface(eglDisplay, eglSurface) } catch (_: Exception) {}
            if (eglContext != EGL14.EGL_NO_CONTEXT) try { EGL14.eglDestroyContext(eglDisplay, eglContext) } catch (_: Exception) {}
            try { EGL14.eglTerminate(eglDisplay) } catch (_: Exception) {}
        }
        eglDisplay = EGL14.EGL_NO_DISPLAY
        eglSurface = EGL14.EGL_NO_SURFACE
        eglContext = EGL14.EGL_NO_CONTEXT
        try { inputSurface?.release() } catch (_: Exception) {}
        inputSurface = null
        frameBuf = null
    }
}
