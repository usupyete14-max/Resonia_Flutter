package com.resonia.studio

import android.app.Activity
import android.content.ClipData
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.util.Size
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.view.Surface
import androidx.core.content.FileProvider
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.abs

object MediaNativeHelper {
    private const val PREFS_NAME = "resonia_export_prefs"
    private const val KEY_TREE_URI = "custom_export_tree_uri"
    private const val STAGED_PREFIX = "resonia_media_"

    fun listMedia(context: Context, kind: String): List<Map<String, Any?>> {
        val wantVideo = kind == "video"
        val wantLive = kind == "live"
        val wantImage = kind == "image" || wantLive
        val collection = when {
            wantVideo -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            wantImage -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            else -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        val projection = if (wantImage) {
            arrayOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.BUCKET_DISPLAY_NAME,
                MediaStore.MediaColumns.MIME_TYPE,
                MediaStore.MediaColumns.DATA
            )
        } else {
            arrayOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.DURATION,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.BUCKET_DISPLAY_NAME
            )
        }
        val items = ArrayList<Map<String, Any?>>()
        val resolver = context.contentResolver
        resolver.query(collection, projection, null, null, "${MediaStore.MediaColumns.DATE_ADDED} DESC")?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val nameCol = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.DISPLAY_NAME)
            val durCol = cursor.getColumnIndex(MediaStore.MediaColumns.DURATION)
            val sizeCol = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE)
            val folderCol = cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_DISPLAY_NAME)
            val mimeCol = cursor.getColumnIndex(MediaStore.MediaColumns.MIME_TYPE)
            val dataCol = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
            var checkedStaticJpg = 0
            while (cursor.moveToNext()) {
                val id = cursor.getLong(idCol)
                val name = cursor.getString(nameCol) ?: "media"
                val mime = if (mimeCol >= 0) (cursor.getString(mimeCol) ?: "").lowercase() else ""
                if (wantLive) {
                    val lowName = name.lowercase()
                    val isGifOrWebp = mime == "image/gif" || mime == "image/webp" ||
                        lowName.endsWith(".gif") || lowName.endsWith(".webp")
                    val looksMotionName = lowName.contains("mvimg") || lowName.contains(".mp.") ||
                        lowName.contains("live") || lowName.contains("motion")
                    var okLive = isGifOrWebp || looksMotionName
                    if (!okLive && (mime == "image/jpeg" || lowName.endsWith(".jpg") || lowName.endsWith(".jpeg")) && checkedStaticJpg < 60 && dataCol >= 0) {
                        checkedStaticJpg++
                        val fPath = cursor.getString(dataCol)
                        if (!fPath.isNullOrEmpty() && isMotionPhotoFile(File(fPath))) {
                            okLive = true
                        }
                    }
                    if (!okLive) continue
                    if (mime == "image/webp" || lowName.endsWith(".webp")) {
                        val fPath = if (dataCol >= 0) cursor.getString(dataCol) else null
                        if (!fPath.isNullOrEmpty() && !isAnimatedWebpOrGif(File(fPath))) {
                            continue
                        }
                    }
                }
                val uri = ContentUris.withAppendedId(collection, id)
                items.add(
                    mapOf(
                        "uri" to uri.toString(),
                        "name" to name,
                        "duration" to if (durCol >= 0) cursor.getLong(durCol) else 0L,
                        "size" to if (sizeCol >= 0) cursor.getLong(sizeCol) else 0L,
                        "folder" to ((if (folderCol >= 0) cursor.getString(folderCol) else null) ?: "Penyimpanan"),
                        "isVideo" to wantVideo,
                        "isImage" to wantImage
                    )
                )
            }
        }
        return items
    }

    private fun isMotionPhotoFile(file: File): Boolean {
        if (!file.exists() || !file.canRead() || file.length() < 1024) return false
        return try {
            val headLen = minOf(65536, file.length().toInt())
            val buf = ByteArray(headLen)
            FileInputStream(file).use { it.read(buf) }
            val text = String(buf, Charsets.ISO_8859_1)
            text.contains("MotionPhoto") || text.contains("MicroVideo") || text.contains("GCamera:MicroVideo")
        } catch (_: Throwable) {
            false
        }
    }

    private fun isAnimatedWebpOrGif(file: File): Boolean {
        if (!file.exists() || !file.canRead()) return false
        return try {
            val headLen = minOf(8192, file.length().toInt())
            val buf = ByteArray(headLen)
            FileInputStream(file).use { it.read(buf) }
            val text = String(buf, Charsets.ISO_8859_1)
            if (text.startsWith("GIF8")) return true
            if (text.startsWith("RIFF") && text.contains("WEBP")) {
                return text.contains("ANIM") || text.contains("ANMF")
            }
            false
        } catch (_: Throwable) {
            false
        }
    }

    private fun findEmbeddedMp4Offset(file: File): Long {
        if (!file.exists() || !file.canRead() || file.length() < 16384) return -1L
        return try {
            // Scan file in chunks for MP4 ftyp header (`....ftyp`) after JPEG SOI
            val len = file.length()
            val buf = ByteArray(65536)
            var offset = 2L
            RandomAccessFile(file, "r").use { raf ->
                while (offset < len - 16) {
                    raf.seek(offset)
                    val read = raf.read(buf)
                    if (read <= 12) break
                    for (i in 4 until read - 8) {
                        if (buf[i] == 0x66.toByte() && buf[i + 1] == 0x74.toByte() &&
                            buf[i + 2] == 0x79.toByte() && buf[i + 3] == 0x70.toByte()
                        ) {
                            val boxSize = ((buf[i - 4].toInt() and 0xFF) shl 24) or
                                ((buf[i - 3].toInt() and 0xFF) shl 16) or
                                ((buf[i - 2].toInt() and 0xFF) shl 8) or
                                (buf[i - 1].toInt() and 0xFF)
                            if (boxSize in 12..128) {
                                return offset + i - 4
                            }
                        }
                    }
                    offset += read - 16
                }
            }
            -1L
        } catch (_: Throwable) {
            -1L
        }
    }

    fun prepareLivePhoto(context: Context, path: String): Map<String, Any?> {
        val f = File(path)
        if (!f.exists()) return mapOf("ok" to false, "reason" to "File tidak ditemukan")
        val low = f.name.lowercase()
        // 1. Check Android Motion Photo (JPEG with embedded MP4)
        val mp4Off = findEmbeddedMp4Offset(f)
        if (mp4Off > 0) {
            val outMp4 = File(context.cacheDir, "resonia_mv_${System.nanoTime()}.mp4")
            try {
                RandomAccessFile(f, "r").use { raf ->
                    raf.seek(mp4Off)
                    FileOutputStream(outMp4).use { fos ->
                        val buf = ByteArray(65536)
                        while (true) {
                            val n = raf.read(buf)
                            if (n == -1) break
                            fos.write(buf, 0, n)
                        }
                    }
                }
                if (getVideoMetadata(outMp4.absolutePath) != null) {
                    return mapOf("ok" to true, "kind" to "video", "path" to outMp4.absolutePath)
                }
                outMp4.delete()
            } catch (_: Throwable) {
                outMp4.delete()
            }
        }

        // 2. Check animated GIF / animated WebP
        if (isAnimatedWebpOrGif(f)) {
            if (low.endsWith(".gif") || low.endsWith(".webp")) {
                return mapOf("ok" to true, "kind" to "animated_image", "path" to path)
            }
        }
        if (low.endsWith(".gif") && f.length() > 1024) {
            return mapOf("ok" to true, "kind" to "animated_image", "path" to path)
        }
        return mapOf("ok" to false, "reason" to "Pilih Foto Live (GIF gerak, WebP gerak, atau Motion Photo).")
    }

    fun getMediaThumbnail(context: Context, uriStr: String, size: Int = 240): ByteArray? {
        return try {
            val uri = Uri.parse(uriStr)
            var bmp: Bitmap? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                bmp = context.contentResolver.loadThumbnail(uri, Size(size, size), null)
            } else {
                val id = ContentUris.parseId(uri)
                val type = context.contentResolver.getType(uri) ?: ""
                bmp = if (type.startsWith("video/")) {
                    @Suppress("DEPRECATION")
                    MediaStore.Video.Thumbnails.getThumbnail(context.contentResolver, id, MediaStore.Video.Thumbnails.MINI_KIND, null)
                } else {
                    @Suppress("DEPRECATION")
                    MediaStore.Images.Thumbnails.getThumbnail(context.contentResolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null)
                }
            }
            if (bmp == null) return null
            val baos = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.JPEG, 78, baos)
            bmp.recycle()
            baos.toByteArray()
        } catch (_: Throwable) {
            null
        }
    }

    fun removeBackgroundBitmap(context: Context, srcPath: String): String {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(srcPath, opts)
        var inSample = 1
        val maxDim = maxOf(opts.outWidth, opts.outHeight)
        while (maxDim / inSample > 960) inSample *= 2
        val decOpts = BitmapFactory.Options().apply { inSampleSize = inSample }
        val srcBmp = BitmapFactory.decodeFile(srcPath, decOpts)
            ?: throw IllegalStateException("Gagal membaca gambar")
        val w = srcBmp.width
        val h = srcBmp.height
        val px = IntArray(w * h)
        srcBmp.getPixels(px, 0, w, 0, 0, w, h)
        srcBmp.recycle()

        // Sample corner & border median color palette (up to 12 border swatches)
        val borderColors = ArrayList<Int>(48)
        for (x in 0 until w step maxOf(1, w / 12)) {
            borderColors.add(px[x])
            borderColors.add(px[(h - 1) * w + x])
        }
        for (y in 0 until h step maxOf(1, h / 12)) {
            borderColors.add(px[y * w])
            borderColors.add(px[y * w + (w - 1)])
        }

        fun colorDistSq(c1: Int, c2: Int): Int {
            val dr = ((c1 shr 16) and 0xFF) - ((c2 shr 16) and 0xFF)
            val dg = ((c1 shr 8) and 0xFF) - ((c2 shr 8) and 0xFF)
            val db = (c1 and 0xFF) - (c2 and 0xFF)
            return dr * dr + dg * dg + db * db
        }

        fun minBorderDistSq(c: Int): Int {
            var best = Int.MAX_VALUE
            for (bc in borderColors) {
                val d = colorDistSq(c, bc)
                if (d < best) best = d
            }
            return best
        }

        // Compute adaptive edge threshold from border variance
        val bgMask = BooleanArray(w * h)
        val queue = IntArray(w * h)
        var qHead = 0
        var qTail = 0
        val hardThreshSq = 46 * 46 // ~color delta per channel
        val stepThreshSq = 28 * 28

        fun enqueueIfBg(idx: Int) {
            if (!bgMask[idx] && minBorderDistSq(px[idx]) <= hardThreshSq) {
                bgMask[idx] = true
                queue[qTail++] = idx
            }
        }

        for (x in 0 until w) {
            enqueueIfBg(x)
            enqueueIfBg((h - 1) * w + x)
        }
        for (y in 0 until h) {
            enqueueIfBg(y * w)
            enqueueIfBg(y * w + w - 1)
        }

        while (qHead < qTail) {
            val cur = queue[qHead++]
            val cx = cur % w
            val cy = cur / w
            val curCol = px[cur]
            fun tryNbr(nx: Int, ny: Int) {
                if (nx < 0 || nx >= w || ny < 0 || ny >= h) return
                val nIdx = ny * w + nx
                if (bgMask[nIdx]) return
                val nCol = px[nIdx]
                if (colorDistSq(curCol, nCol) <= stepThreshSq && minBorderDistSq(nCol) <= hardThreshSq * 2) {
                    bgMask[nIdx] = true
                    queue[qTail++] = nIdx
                }
            }
            tryNbr(cx - 1, cy)
            tryNbr(cx + 1, cy)
            tryNbr(cx, cy - 1)
            tryNbr(cx, cy + 1)
        }

        // Feather foreground pixels touching background for clean edges
        for (y in 0 until h) {
            for (x in 0 until w) {
                val idx = y * w + x
                if (bgMask[idx]) {
                    px[idx] = px[idx] and 0x00FFFFFF
                } else {
                    var bgNeighbors = 0
                    if (x > 0 && bgMask[idx - 1]) bgNeighbors++
                    if (x + 1 < w && bgMask[idx + 1]) bgNeighbors++
                    if (y > 0 && bgMask[idx - w]) bgNeighbors++
                    if (y + 1 < h && bgMask[idx + w]) bgNeighbors++
                    if (bgNeighbors >= 2) {
                        val a = (((px[idx] ushr 24) and 0xFF) * (4 - bgNeighbors) / 4).coerceIn(0, 255)
                        px[idx] = (a shl 24) or (px[idx] and 0x00FFFFFF)
                    }
                }
            }
        }

        val outBmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        outBmp.setPixels(px, 0, w, 0, 0, w, h)
        val outFile = File(context.cacheDir, "resonia_cutout_${System.nanoTime()}.png")
        FileOutputStream(outFile).use { fos ->
            outBmp.compress(Bitmap.CompressFormat.PNG, 95, fos)
        }
        outBmp.recycle()
        return outFile.absolutePath
    }

    fun stageContentUri(context: Context, uriStr: String): Map<String, Any?> {
        val uri = Uri.parse(uriStr)
        if (uri.scheme != "content" || uri.authority != "media") {
            throw IllegalArgumentException("URI media tidak valid")
        }
        return stageAnyUri(context, uri)
    }

    fun stageAnyUri(context: Context, uri: Uri): Map<String, Any?> {
        val resolver = context.contentResolver
        val mime = resolver.getType(uri) ?: "application/octet-stream"
        var name = "media"
        resolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val n = c.getString(0)
                if (!n.isNullOrEmpty()) name = n
            }
        }
        val ext = name.substringAfterLast('.', "bin")
        val out = File(context.cacheDir, "${STAGED_PREFIX}${System.nanoTime()}.$ext")
        var ok = false
        try {
            resolver.openInputStream(uri)?.use { input ->
                FileOutputStream(out).use { output ->
                    val buf = ByteArray(65536)
                    while (true) {
                        val n = input.read(buf)
                        if (n == -1) break
                        output.write(buf, 0, n)
                    }
                    output.flush()
                }
            } ?: throw IllegalStateException("Gagal membuka stream media")
            ok = true
            return mapOf(
                "path" to out.absolutePath,
                "name" to name,
                "mime" to mime,
                "size" to out.length()
            )
        } finally {
            if (!ok) out.delete()
        }
    }

    /**
     * Decodes any audio or video file's audio track natively using MediaExtractor + MediaCodec
     * into a clean 16-bit PCM WAV file in cache. Instant and works offline for MP3, WAV, M4A,
     * OGG, FLAC, OPUS, MP4, MKV, MOV, WEBM, 3GP without WebView or real-time recording.
     */
    fun decodeToWav(context: Context, inputPath: String, targetSampleRate: Int = 0): Map<String, Any> {
        val extractor = MediaExtractor()
        extractor.setDataSource(inputPath)
        var trackIndex = -1
        var format: MediaFormat? = null
        for (i in 0 until extractor.trackCount) {
            val f = extractor.getTrackFormat(i)
            val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith("audio/")) {
                trackIndex = i
                format = f
                break
            }
        }
        if (trackIndex < 0 || format == null) {
            extractor.release()
            throw IllegalStateException("File ini tidak memiliki trek audio.")
        }

        extractor.selectTrack(trackIndex)
        val mime = format.getString(MediaFormat.KEY_MIME)!!
        var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

        val outFile = File(context.cacheDir, "resonia_dec_${System.nanoTime()}.wav")
        val codec = MediaCodec.createDecoderByType(mime)
        var pcmBytes = 0L

        try {
            codec.configure(format, null, null, 0)
            codec.start()

            RandomAccessFile(outFile, "rw").use { raf ->
                // Write placeholder 44-byte WAV header
                raf.write(ByteArray(44))

                val info = MediaCodec.BufferInfo()
                var sawInputEOS = false
                var sawOutputEOS = false

                while (!sawOutputEOS) {
                    if (!sawInputEOS) {
                        val inIdx = codec.dequeueInputBuffer(5000)
                        if (inIdx >= 0) {
                            val ib = codec.getInputBuffer(inIdx)!!
                            val sampleSize = extractor.readSampleData(ib, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                sawInputEOS = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, sampleSize, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }

                    val outIdx = codec.dequeueOutputBuffer(info, 5000)
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val outFmt = codec.outputFormat
                        if (outFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                    } else if (outIdx >= 0) {
                        val ob = codec.getOutputBuffer(outIdx)
                        if (ob != null && info.size > 0) {
                            ob.position(info.offset)
                            ob.limit(info.offset + info.size)
                            val chunk = ByteArray(info.size)
                            ob.get(chunk)
                            raf.write(chunk)
                            pcmBytes += chunk.size
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            sawOutputEOS = true
                        }
                    }
                }

                // Patch WAV header
                val outCh = maxOf(1, minOf(2, channels))
                writeWavHeader(raf, pcmBytes, sampleRate, outCh)
            }
        } finally {
            try { codec.stop() } catch (_: Exception) {}
            try { codec.release() } catch (_: Exception) {}
            extractor.release()
        }

        if (pcmBytes <= 0) {
            outFile.delete()
            throw IllegalStateException("Audio kosong atau gagal didekode.")
        }

        val ch = maxOf(1, minOf(2, channels))
        val durSec = pcmBytes.toDouble() / (sampleRate * ch * 2)
        return mapOf(
            "wavPath" to outFile.absolutePath,
            "sampleRate" to sampleRate,
            "channels" to ch,
            "duration" to durSec
        )
    }

    private fun writeWavHeader(raf: RandomAccessFile, dataSize: Long, sampleRate: Int, channels: Int) {
        raf.seek(0)
        val byteRate = sampleRate * channels * 2
        val blockAlign = (channels * 2).toShort()
        val hdr = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        hdr.put("RIFF".toByteArray(Charsets.US_ASCII))
        hdr.putInt((36 + dataSize).toInt())
        hdr.put("WAVE".toByteArray(Charsets.US_ASCII))
        hdr.put("fmt ".toByteArray(Charsets.US_ASCII))
        hdr.putInt(16)
        hdr.putShort(1) // PCM
        hdr.putShort(channels.toShort())
        hdr.putInt(sampleRate)
        hdr.putInt(byteRate)
        hdr.putShort(blockAlign)
        hdr.putShort(16)
        hdr.put("data".toByteArray(Charsets.US_ASCII))
        hdr.putInt(dataSize.toInt())
        raf.write(hdr.array())
    }

    fun extractVideoCover(context: Context, videoPath: String): String? {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(videoPath)
            val durMs = (mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 2000L)
            val atUs = minOf(1000L, durMs / 2) * 1000L
            val bmp = mmr.getFrameAtTime(atUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: mmr.frameAtTime
                ?: return null
            val out = File(context.cacheDir, "resonia_cov_${System.nanoTime()}.jpg")
            FileOutputStream(out).use { fos ->
                bmp.compress(Bitmap.CompressFormat.JPEG, 90, fos)
            }
            bmp.recycle()
            out.absolutePath
        } catch (_: Exception) {
            null
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }
    }

    fun getVideoMetadata(videoPath: String): Map<String, Any>? {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(videoPath)
            val w = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val dur = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val rot = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val rw = if (rot == 90 || rot == 270) h else w
            val rh = if (rot == 90 || rot == 270) w else h
            if (rw <= 0 || rh <= 0 || dur <= 0) null
            else mapOf("width" to rw, "height" to rh, "duration" to dur / 1000.0)
        } catch (_: Exception) {
            null
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }
    }

    fun saveCustomTreeUri(context: Context, uri: Uri) {
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        context.contentResolver.takePersistableUriPermission(uri, flags)
        context.getSharedPreferences(PREFS_NAME, Activity.MODE_PRIVATE)
            .edit()
            .putString(KEY_TREE_URI, uri.toString())
            .apply()
    }

    fun getExportFolderState(context: Context): Map<String, Any?> {
        val sp = context.getSharedPreferences(PREFS_NAME, Activity.MODE_PRIVATE)
        val s = sp.getString(KEY_TREE_URI, null)
        var valid = false
        if (s != null) {
            try {
                val tree = Uri.parse(s)
                for (up in context.contentResolver.persistedUriPermissions) {
                    if (up.uri == tree && up.isWritePermission) {
                        valid = true
                        break
                    }
                }
            } catch (_: Exception) {}
            if (!valid) sp.edit().remove(KEY_TREE_URI).apply()
        }
        return mapOf("picked" to (s != null), "valid" to valid, "treeUri" to if (valid) s else null)
    }

    fun saveFileToTarget(context: Context, srcPath: String, filename: String, mime: String, targetDir: String): Map<String, Any?> {
        val src = File(srcPath)
        if (!src.exists()) throw IllegalStateException("File sumber tidak ditemukan")

        if (targetDir.equals("custom", ignoreCase = true)) {
            val treeStr = context.getSharedPreferences(PREFS_NAME, Activity.MODE_PRIVATE).getString(KEY_TREE_URI, null)
                ?: throw IllegalStateException("Folder tujuan belum dipilih")
            val treeUri = Uri.parse(treeStr)
            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, DocumentsContract.getTreeDocumentId(treeUri))
            val created = DocumentsContract.createDocument(context.contentResolver, docUri, mime, filename)
                ?: throw IllegalStateException("Gagal membuat file di folder terpilih")
            context.contentResolver.openOutputStream(created)?.use { out ->
                FileInputStream(src).use { input -> copyStream(input, out) }
            } ?: throw IllegalStateException("Gagal membuka stream folder terpilih")
            return mapOf("saved" to true, "path" to created.toString(), "uri" to created.toString())
        }

        val isVideo = mime.startsWith("video/") || filename.endsWith(".mp4", true)
        val isImage = mime.startsWith("image/") || filename.endsWith(".png", true) || filename.endsWith(".jpg", true)
        val baseFolder = when {
            isImage && targetDir.equals("downloads", true) -> Environment.DIRECTORY_DOWNLOADS
            isImage && targetDir.equals("movies", true) -> Environment.DIRECTORY_PICTURES
            isImage -> Environment.DIRECTORY_DCIM
            !isVideo -> Environment.DIRECTORY_DOWNLOADS
            targetDir.equals("movies", true) -> Environment.DIRECTORY_MOVIES
            targetDir.equals("downloads", true) -> Environment.DIRECTORY_DOWNLOADS
            else -> Environment.DIRECTORY_DCIM
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$baseFolder/Resonia")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = when {
                baseFolder == Environment.DIRECTORY_DOWNLOADS -> MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                isImage -> MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                else -> MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            val resolver = context.contentResolver
            val target = resolver.insert(collection, values) ?: throw IllegalStateException("Gagal membuat entri MediaStore")
            try {
                resolver.openOutputStream(target)?.use { out ->
                    FileInputStream(src).use { input -> copyStream(input, out) }
                } ?: throw IllegalStateException("Gagal membuka OutputStream")
            } catch (e: Exception) {
                try { resolver.delete(target, null, null) } catch (_: Exception) {}
                throw e
            }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(target, values, null, null)
            return mapOf("saved" to true, "path" to "$baseFolder/Resonia/$filename", "uri" to target.toString())
        } else {
            @Suppress("DEPRECATION")
            val dir = File(Environment.getExternalStoragePublicDirectory(baseFolder), "Resonia")
            if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("Gagal membuat folder ${dir.absolutePath}")
            val outFile = File(dir, filename)
            FileOutputStream(outFile).use { fos -> FileInputStream(src).use { input -> copyStream(input, fos) } }
            try { MediaScannerConnection.scanFile(context, arrayOf(outFile.absolutePath), arrayOf(mime), null) } catch (_: Exception) {}
            val uri = try {
                FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", outFile).toString()
            } catch (_: Exception) { null }
            return mapOf("saved" to true, "path" to outFile.absolutePath, "uri" to uri)
        }
    }

    private fun resolveShareUri(activity: Activity, pathOrUri: String, fallbackUri: String? = null): Uri {
        if (pathOrUri.startsWith("content://")) {
            return Uri.parse(pathOrUri)
        }
        val f = File(pathOrUri)
        if (!f.exists()) {
            if (!fallbackUri.isNullOrBlank()) {
                return resolveShareUri(activity, fallbackUri, null)
            }
            throw IllegalStateException("File video tidak ditemukan")
        }
        return try {
            FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", f)
        } catch (_: IllegalArgumentException) {
            val staged = File(activity.cacheDir, "resonia_share_${f.name}")
            f.copyTo(staged, overwrite = true)
            FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", staged)
        }
    }

    fun shareFile(activity: Activity, pathOrUri: String, mime: String, title: String, fallbackUri: String? = null) {
        val uri = resolveShareUri(activity, pathOrUri, fallbackUri)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri("", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(send, title).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        activity.startActivity(chooser)
    }

    fun shareToTikTok(activity: Activity, pathOrUri: String, title: String, fallbackUri: String? = null): Boolean {
        val uri = resolveShareUri(activity, pathOrUri, fallbackUri)
        val candidates = listOf(
            "com.zhiliaoapp.musically",
            "com.ss.android.ugc.trill",
            "com.zhiliaoapp.musically.go"
        )
        val pm = activity.packageManager
        for (pkg in candidates) {
            val installed = try {
                pm.getPackageInfo(pkg, 0)
                true
            } catch (_: Exception) {
                false
            }
            if (!installed) continue
            try {
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "video/mp4"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newRawUri("", uri)
                    setPackage(pkg)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                if (intent.resolveActivity(pm) != null) {
                    activity.startActivity(intent)
                    return true
                }
            } catch (_: Exception) {}
        }
        shareFile(activity, pathOrUri, "video/mp4", title, fallbackUri)
        return false
    }

    fun getCacheBytes(context: Context): Long {
        var total = 0L
        context.cacheDir.listFiles()?.forEach { f ->
            if (f.name.startsWith("resonia_")) total += sizeOf(f)
        }
        return total
    }

    fun clearCache(context: Context, protectedPaths: Set<String>): Long {
        var freed = 0L
        context.cacheDir.listFiles()?.forEach { f ->
            if (!f.name.startsWith("resonia_")) return@forEach
            if (protectedPaths.contains(f.absolutePath)) return@forEach
            freed += deleteTree(f)
        }
        return freed
    }

    private fun sizeOf(f: File): Long {
        if (f.isFile) return f.length()
        var t = 0L
        f.listFiles()?.forEach { t += sizeOf(it) }
        return t
    }

    private fun deleteTree(f: File): Long {
        var freed = 0L
        if (f.isDirectory) {
            f.listFiles()?.forEach { freed += deleteTree(it) }
        } else {
            freed = f.length()
        }
        f.delete()
        return freed
    }

    private fun copyStream(input: InputStream, output: OutputStream) {
        val buf = ByteArray(65536)
        while (true) {
            val n = input.read(buf)
            if (n == -1) break
            output.write(buf, 0, n)
        }
        output.flush()
    }
}

/**
 * Fast sequential background video frame decoder using MediaCodec + SurfaceTexture + GLES FBO.
 * Eliminates HTML <video> seek glitches/stalls during video export and preserves orientation & aspect.
 */
class BgVideoDecoder(videoPath: String, val outW: Int, val outH: Int) {
    private val extractor = MediaExtractor()
    private var codec: MediaCodec? = null
    private var durationUs = 0L
    private var rotationDeg = 0

    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var oesTex = 0
    private var surfaceTexture: SurfaceTexture? = null
    private var decodeSurface: Surface? = null
    private var program = 0
    private var posLoc = 0
    private var texLoc = 0
    private var matLoc = 0
    private var quadBuf: FloatBuffer? = null
    private var fbo = 0
    private var fboTex = 0

    private var sawInputEOS = false
    private var sawOutputEOS = false
    private var lastFrameUs = Long.MIN_VALUE
    private var lastRgba: ByteArray? = null
    private val pixelBuf = ByteBuffer.allocateDirect(outW * outH * 4).order(ByteOrder.nativeOrder())

    init {
        val mmr = MediaMetadataRetriever()
        try {
            mmr.setDataSource(videoPath)
            rotationDeg = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            durationUs = (mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 1000L) * 1000L
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }

        extractor.setDataSource(videoPath)
        var trackIndex = -1
        var format: MediaFormat? = null
        for (i in 0 until extractor.trackCount) {
            val f = extractor.getTrackFormat(i)
            val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith("video/")) {
                trackIndex = i
                format = f
                break
            }
        }
        if (trackIndex < 0 || format == null) throw IllegalStateException("Track video tidak ditemukan")
        extractor.selectTrack(trackIndex)
        if (format.containsKey(MediaFormat.KEY_DURATION)) {
            durationUs = maxOf(durationUs, format.getLong(MediaFormat.KEY_DURATION))
        }

        initGl()
        val mime = format.getString(MediaFormat.KEY_MIME)!!
        codec = MediaCodec.createDecoderByType(mime).apply {
            configure(format, decodeSurface, null, 0)
            start()
        }
    }

    private fun initGl() {
        eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val ver = IntArray(2)
        EGL14.eglInitialize(eglDisplay, ver, 0, ver, 1)
        val cfgAttribs = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_NONE
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val num = IntArray(1)
        EGL14.eglChooseConfig(eglDisplay, cfgAttribs, 0, configs, 0, 1, num, 0)
        val cfg = configs[0] ?: throw IllegalStateException("EGL config latar tidak tersedia")
        eglContext = EGL14.eglCreateContext(eglDisplay, cfg, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0)
        eglSurface = EGL14.eglCreatePbufferSurface(eglDisplay, cfg, intArrayOf(EGL14.EGL_WIDTH, outW, EGL14.EGL_HEIGHT, outH, EGL14.EGL_NONE), 0)
        EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)

        val texs = IntArray(1)
        GLES20.glGenTextures(1, texs, 0)
        oesTex = texs[0]
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTex)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)

        surfaceTexture = SurfaceTexture(oesTex)
        decodeSurface = Surface(surfaceTexture)

        val fbos = IntArray(1)
        GLES20.glGenFramebuffers(1, fbos, 0)
        fbo = fbos[0]
        val ftex = IntArray(1)
        GLES20.glGenTextures(1, ftex, 0)
        fboTex = ftex[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, fboTex)
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, outW, outH, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
        GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, fboTex, 0)

        val vs = """
            attribute vec2 aPos;
            attribute vec2 aTex;
            uniform mat4 uMat;
            varying vec2 vTex;
            void main() {
                gl_Position = vec4(aPos, 0.0, 1.0);
                vTex = (uMat * vec4(aTex, 0.0, 1.0)).xy;
            }
        """.trimIndent()
        val fs = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 vTex;
            uniform samplerExternalOES uTex;
            void main() {
                gl_FragColor = texture2D(uTex, vTex);
            }
        """.trimIndent()
        val vsh = GLES20.glCreateShader(GLES20.GL_VERTEX_SHADER).also { GLES20.glShaderSource(it, vs); GLES20.glCompileShader(it) }
        val fsh = GLES20.glCreateShader(GLES20.GL_FRAGMENT_SHADER).also { GLES20.glShaderSource(it, fs); GLES20.glCompileShader(it) }
        program = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, vsh); GLES20.glAttachShader(it, fsh); GLES20.glLinkProgram(it)
            GLES20.glDeleteShader(vsh); GLES20.glDeleteShader(fsh)
        }
        posLoc = GLES20.glGetAttribLocation(program, "aPos")
        texLoc = GLES20.glGetAttribLocation(program, "aTex")
        matLoc = GLES20.glGetUniformLocation(program, "uMat")

        // Flip Y in FBO readback so glReadPixels gives top-down RGBA directly
        val quad = floatArrayOf(
            -1f, -1f, 0f, 1f,
             1f, -1f, 1f, 1f,
            -1f,  1f, 0f, 0f,
             1f,  1f, 1f, 0f
        )
        quadBuf = ByteBuffer.allocateDirect(quad.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
            put(quad); position(0)
        }
    }

    fun frameAt(tSec: Double): ByteArray? {
        val dur = maxOf(100_000L, durationUs)
        val wantUs = ((tSec * 1_000_000.0).toLong() % dur + dur) % dur

        if (lastRgba != null && abs(wantUs - lastFrameUs) <= 15_000L) {
            return lastRgba
        }

        if (lastFrameUs != Long.MIN_VALUE && wantUs < lastFrameUs - 40_000L) {
            extractor.seekTo(wantUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            codec?.flush()
            sawInputEOS = false
            sawOutputEOS = false
            lastFrameUs = Long.MIN_VALUE
        }

        val dec = codec ?: return lastRgba
        val info = MediaCodec.BufferInfo()
        val stMat = FloatArray(16)
        val deadline = System.currentTimeMillis() + 3000L

        while (!sawOutputEOS && System.currentTimeMillis() < deadline) {
            if (!sawInputEOS) {
                val inIdx = dec.dequeueInputBuffer(3000)
                if (inIdx >= 0) {
                    val ib = dec.getInputBuffer(inIdx)!!
                    val sz = extractor.readSampleData(ib, 0)
                    if (sz < 0) {
                        dec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        sawInputEOS = true
                    } else {
                        dec.queueInputBuffer(inIdx, 0, sz, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }

            val outIdx = dec.dequeueOutputBuffer(info, 3000)
            if (outIdx >= 0) {
                val pts = info.presentationTimeUs
                val isEos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                val render = !isEos && info.size > 0 && (pts >= wantUs - 16_000L || lastFrameUs == Long.MIN_VALUE)
                dec.releaseOutputBuffer(outIdx, render)
                if (render) {
                    EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
                    val st = surfaceTexture!!
                    st.updateTexImage()
                    st.getTransformMatrix(stMat)

                    GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
                    GLES20.glViewport(0, 0, outW, outH)
                    GLES20.glUseProgram(program)
                    val qb = quadBuf!!
                    qb.position(0)
                    GLES20.glEnableVertexAttribArray(posLoc)
                    GLES20.glVertexAttribPointer(posLoc, 2, GLES20.GL_FLOAT, false, 16, qb)
                    qb.position(2)
                    GLES20.glEnableVertexAttribArray(texLoc)
                    GLES20.glVertexAttribPointer(texLoc, 2, GLES20.GL_FLOAT, false, 16, qb)
                    GLES20.glUniformMatrix4fv(matLoc, 1, false, stMat, 0)
                    GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
                    GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTex)
                    GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

                    pixelBuf.clear()
                    GLES20.glReadPixels(0, 0, outW, outH, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixelBuf)
                    val arr = ByteArray(outW * outH * 4)
                    pixelBuf.position(0)
                    pixelBuf.get(arr)
                    lastRgba = arr
                    lastFrameUs = pts
                    if (pts >= wantUs - 16_000L) return arr
                }
                if (isEos) {
                    sawOutputEOS = true
                    break
                }
            }
        }
        return lastRgba
    }

    fun close() {
        try { codec?.stop() } catch (_: Exception) {}
        try { codec?.release() } catch (_: Exception) {}
        codec = null
        try { extractor.release() } catch (_: Exception) {}
        try { decodeSurface?.release() } catch (_: Exception) {}
        try { surfaceTexture?.release() } catch (_: Exception) {}
        if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
            try { EGL14.eglMakeCurrent(eglDisplay, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT) } catch (_: Exception) {}
            if (eglSurface != EGL14.EGL_NO_SURFACE) try { EGL14.eglDestroySurface(eglDisplay, eglSurface) } catch (_: Exception) {}
            if (eglContext != EGL14.EGL_NO_CONTEXT) try { EGL14.eglDestroyContext(eglDisplay, eglContext) } catch (_: Exception) {}
            try { EGL14.eglTerminate(eglDisplay) } catch (_: Exception) {}
        }
        eglDisplay = EGL14.EGL_NO_DISPLAY
        eglSurface = EGL14.EGL_NO_SURFACE
        eglContext = EGL14.EGL_NO_CONTEXT
    }
}
