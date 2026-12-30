package com.resonia.studio

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.os.Process
import android.os.SystemClock
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.resonia.studio/native"
        private const val REQ_PERMS = 4001
        private const val REQ_FOLDER = 4002
        private const val REQ_FILE = 4003
        private const val REQ_NOTIF = 4004
        private const val EXTRA_SHARE_CONSUMED = "resonia_share_consumed"
    }

    private val bgExec = Executors.newCachedThreadPool()
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingFolderResult: MethodChannel.Result? = null
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingNotifResult: MethodChannel.Result? = null

    private var exporter: HardwareVideoExporter? = null
    private var bgDecoder: BgVideoDecoder? = null
    private var covDecoder: BgVideoDecoder? = null
    private var expBgDecoder: BgVideoDecoder? = null
    private var expCovDecoder: BgVideoDecoder? = null
    private var lastCpuMs: Long = Process.getElapsedCpuTime()
    private var lastWallMs: Long = SystemClock.elapsedRealtime()
    private var lastCpuPct: Double = 0.0
    private var exportUsesBackground = true
    private var exportTitle = "Mengekspor video"
    private var nativeChannel: MethodChannel? = null
    @Volatile
    private var pendingSharedMedia: Map<String, Any?>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            handleIncomingIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun resetIntentToMain() {
        setIntent(Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
        })
    }

    private fun handleIncomingIntent(inIntent: Intent?) {
        if (inIntent == null) return
        if ((inIntent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            pendingSharedMedia = null
            resetIntentToMain()
            return
        }
        if (inIntent.getBooleanExtra(EXTRA_SHARE_CONSUMED, false)) {
            resetIntentToMain()
            return
        }
        val action = inIntent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        var streamUri: Uri? = if (action == Intent.ACTION_SEND_MULTIPLE) {
            val list: ArrayList<Uri>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                inIntent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                inIntent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            list?.firstOrNull()
        } else {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                inIntent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                inIntent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
        }
        if (streamUri == null && inIntent.clipData != null && inIntent.clipData!!.itemCount > 0) {
            streamUri = inIntent.clipData!!.getItemAt(0).uri
        }

        val extraText = inIntent.getStringExtra(Intent.EXTRA_TEXT)
            ?: inIntent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
        val extraSubject = inIntent.getStringExtra(Intent.EXTRA_SUBJECT)
        val mime = inIntent.type ?: streamUri?.let { contentResolver.getType(it) } ?: ""

        if (streamUri == null && extraText.isNullOrBlank()) {
            inIntent.putExtra(EXTRA_SHARE_CONSUMED, true)
            resetIntentToMain()
            return
        }

        // Mark intent consumed and replace Activity intent so returning from Recents or recreate never replays it
        inIntent.putExtra(EXTRA_SHARE_CONSUMED, true)
        inIntent.action = null
        resetIntentToMain()

        val eventId = System.nanoTime()
        val uri = streamUri
        if (uri != null) {
            bgExec.execute {
                try {
                    val staged = MediaNativeHelper.stageAnyUri(this, uri).toMutableMap()
                    staged["eventId"] = eventId
                    staged["kind"] = "file"
                    if (mime.isNotEmpty()) staged["mime"] = mime
                    if (!extraText.isNullOrBlank()) staged["text"] = extraText
                    runOnUiThread {
                        val ch = nativeChannel
                        if (ch != null) {
                            ch.invokeMethod("onSharedMedia", staged)
                        } else {
                            pendingSharedMedia = staged
                        }
                    }
                } catch (_: Throwable) {}
            }
        } else if (!extraText.isNullOrBlank()) {
            val payload = mapOf<String, Any?>(
                "eventId" to eventId,
                "kind" to "text",
                "text" to extraText,
                "subject" to extraSubject,
                "mime" to mime
            )
            val ch = nativeChannel
            if (ch != null) {
                ch.invokeMethod("onSharedMedia", payload)
            } else {
                pendingSharedMedia = payload
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nativeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                handleMethod(call, result)
            }
        }
    }

    private fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestStoragePermission" -> requestStoragePermission(result)
            "listMedia" -> {
                val kind = call.argument<String>("kind") ?: "audio"
                bgExec.execute {
                    try {
                        val items = MediaNativeHelper.listMedia(this, kind)
                        runOnUiThread { result.success(items) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("LIST_ERR", e.message, null) }
                    }
                }
            }
            "getMediaThumbnail" -> {
                val uri = call.argument<String>("uri") ?: ""
                val sz = call.argument<Int>("size") ?: 240
                bgExec.execute {
                    val bytes = MediaNativeHelper.getMediaThumbnail(this, uri, sz)
                    runOnUiThread { result.success(bytes) }
                }
            }
            "removeImageBg" -> {
                val path = call.argument<String>("path") ?: ""
                bgExec.execute {
                    try {
                        val out = MediaNativeHelper.removeBackgroundBitmap(this, path)
                        runOnUiThread { result.success(out) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("BGRM_ERR", e.message, null) }
                    }
                }
            }
            "prepareLivePhoto" -> {
                val path = call.argument<String>("path") ?: ""
                bgExec.execute {
                    try {
                        val res = MediaNativeHelper.prepareLivePhoto(this, path)
                        runOnUiThread { result.success(res) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("LIVE_ERR", e.message, null) }
                    }
                }
            }
            "stageMedia" -> {
                val uri = call.argument<String>("uri") ?: ""
                bgExec.execute {
                    try {
                        val info = MediaNativeHelper.stageContentUri(this, uri)
                        runOnUiThread { result.success(info) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("STAGE_ERR", e.message, null) }
                    }
                }
            }
            "decodeToWav" -> {
                val path = call.argument<String>("path") ?: ""
                bgExec.execute {
                    try {
                        val info = MediaNativeHelper.decodeToWav(this, path)
                        runOnUiThread { result.success(info) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("DECODE_ERR", e.message, null) }
                    }
                }
            }
            "extractVideoCover" -> {
                val path = call.argument<String>("path") ?: ""
                bgExec.execute {
                    val out = try { MediaNativeHelper.extractVideoCover(this, path) } catch (_: Throwable) { null }
                    runOnUiThread { result.success(out) }
                }
            }
            "getVideoMetadata" -> {
                val path = call.argument<String>("path") ?: ""
                bgExec.execute {
                    val meta = try { MediaNativeHelper.getVideoMetadata(path) } catch (_: Throwable) { null }
                    runOnUiThread { result.success(meta) }
                }
            }
            "pickExportFolder" -> pickExportFolder(result)
            "pickSystemFile" -> {
                val kind = call.argument<String>("kind") ?: "audio"
                val allowVideo = call.argument<Boolean>("allowVideo") ?: false
                pickSystemFile(kind, allowVideo, result)
            }
            "getExportFolderState" -> result.success(MediaNativeHelper.getExportFolderState(this))
            "saveFile" -> {
                val srcPath = call.argument<String>("srcPath") ?: ""
                val filename = call.argument<String>("filename") ?: "resonia_export.mp4"
                val mime = call.argument<String>("mime") ?: "video/mp4"
                val targetDir = call.argument<String>("targetDir") ?: "dcim"
                bgExec.execute {
                    try {
                        val res = MediaNativeHelper.saveFileToTarget(this, srcPath, filename, mime, targetDir)
                        runOnUiThread { result.success(res) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("SAVE_ERR", e.message, null) }
                    }
                }
            }
            "shareFile" -> {
                val path = call.argument<String>("path") ?: ""
                val mime = call.argument<String>("mime") ?: "video/mp4"
                val title = call.argument<String>("title") ?: "Bagikan"
                val fallbackUri = call.argument<String>("fallbackUri")
                try {
                    MediaNativeHelper.shareFile(this, path, mime, title, fallbackUri)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SHARE_ERR", e.message, null)
                }
            }
            "shareToTikTok" -> {
                val path = call.argument<String>("path") ?: ""
                val title = call.argument<String>("title") ?: "Bagikan ke TikTok"
                val fallbackUri = call.argument<String>("fallbackUri")
                try {
                    val direct = MediaNativeHelper.shareToTikTok(this, path, title, fallbackUri)
                    result.success(direct)
                } catch (e: Exception) {
                    result.error("TIKTOK_ERR", e.message, null)
                }
            }
            "getCacheSize" -> {
                bgExec.execute {
                    val bytes = MediaNativeHelper.getCacheBytes(this)
                    runOnUiThread { result.success(bytes) }
                }
            }
            "clearCache" -> {
                val keep = (call.argument<List<String>>("keep") ?: emptyList()).toSet()
                bgExec.execute {
                    val freed = MediaNativeHelper.clearCache(this, keep)
                    runOnUiThread { result.success(freed) }
                }
            }
            "setSystemBars" -> {
                val dark = call.argument<Boolean>("dark") ?: false
                runOnUiThread {
                    try {
                        val ctrl = WindowCompat.getInsetsController(window, window.decorView)
                        ctrl.isAppearanceLightStatusBars = !dark
                        ctrl.isAppearanceLightNavigationBars = !dark
                    } catch (_: Exception) {}
                    result.success(true)
                }
            }
            "setKeepScreenOn" -> {
                val on = call.argument<Boolean>("on") ?: false
                runOnUiThread {
                    if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
            }
            "setAppIcon" -> {
                val idx = (call.argument<Int>("index") ?: 0).coerceIn(0, 8)
                try {
                    val pm = packageManager
                    val enableComp = ComponentName(packageName, "$packageName.LauncherIcon$idx")
                    if (pm.getComponentEnabledSetting(enableComp) != PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                        pm.setComponentEnabledSetting(
                            enableComp,
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                            PackageManager.DONT_KILL_APP
                        )
                    }
                    for (i in 0..8) {
                        if (i != idx) {
                            val comp = ComponentName(packageName, "$packageName.LauncherIcon$i")
                            if (pm.getComponentEnabledSetting(comp) != PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                                pm.setComponentEnabledSetting(
                                    comp,
                                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                                    PackageManager.DONT_KILL_APP
                                )
                            }
                        }
                    }
                    result.success(true)
                } catch (e: Throwable) {
                    result.error("ICON_ERR", e.message, null)
                }
            }
            "getPerfStats" -> {
                bgExec.execute {
                    try {
                        val mi = Debug.MemoryInfo()
                        Debug.getMemoryInfo(mi)
                        val pssMb = mi.totalPss / 1024.0
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                        val sysMi = ActivityManager.MemoryInfo()
                        am?.getMemoryInfo(sysMi)
                        val availSysMb = sysMi.availMem / (1024.0 * 1024.0)
                        val totalSysMb = sysMi.totalMem / (1024.0 * 1024.0)

                        val isLowRam = am?.isLowRamDevice == true
                        val nowCpu = Process.getElapsedCpuTime()
                        val nowWall = SystemClock.elapsedRealtime()
                        val cores = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
                        val dWall = (nowWall - lastWallMs).coerceAtLeast(1L)
                        if (nowWall - lastWallMs >= 250L) {
                            val dCpu = (nowCpu - lastCpuMs).coerceAtLeast(0L)
                            lastCpuPct = ((dCpu.toDouble() / (dWall.toDouble() * cores)) * 100.0).coerceIn(0.0, 100.0)
                            lastCpuMs = nowCpu
                            lastWallMs = nowWall
                        }
                        val recommendedPerf = when {
                            isLowRam || totalSysMb <= 3500.0 || cores <= 4 -> "low"
                            totalSysMb >= 5800.0 && cores >= 8 -> "high"
                            else -> "balanced"
                        }
                        runOnUiThread {
                            result.success(
                                mapOf(
                                    "appRamMb" to pssMb,
                                    "availSysRamMb" to availSysMb,
                                    "totalSysRamMb" to totalSysMb,
                                    "cpuPercent" to lastCpuPct,
                                    "cpuCores" to cores,
                                    "isLowRam" to isLowRam,
                                    "recommendedPerf" to recommendedPerf,
                                    "hardwareLabel" to "${Build.MANUFACTURER} ${Build.MODEL}"
                                )
                            )
                        }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("PERF_ERR", e.message, null) }
                    }
                }
            }
            "consumeSharedMedia" -> {
                val pending = pendingSharedMedia
                pendingSharedMedia = null
                result.success(pending)
            }
            "openUrl" -> {
                val url = call.argument<String>("url") ?: ""
                try {
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }
            // Background Video Frame Decoder (during export)
            "bgVideoOpen" -> {
                val path = call.argument<String>("path") ?: ""
                val w = call.argument<Int>("width") ?: 270
                val h = call.argument<Int>("height") ?: 480
                bgExec.execute {
                    try {
                        bgDecoder?.close()
                        bgDecoder = BgVideoDecoder(path, w, h)
                        runOnUiThread { result.success(true) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("BG_OPEN_ERR", e.message, null) }
                    }
                }
            }
            "bgVideoFrameAt" -> {
                val t = call.argument<Double>("time") ?: 0.0
                bgExec.execute {
                    val bytes = try { bgDecoder?.frameAt(t) } catch (_: Throwable) { null }
                    runOnUiThread { result.success(bytes) }
                }
            }
            "bgVideoClose" -> {
                bgExec.execute {
                    try { bgDecoder?.close() } catch (_: Throwable) {}
                    bgDecoder = null
                    runOnUiThread { result.success(true) }
                }
            }
            "covVideoOpen" -> {
                val path = call.argument<String>("path") ?: ""
                val w = call.argument<Int>("width") ?: 540
                val h = call.argument<Int>("height") ?: 540
                bgExec.execute {
                    try {
                        covDecoder?.close()
                        covDecoder = BgVideoDecoder(path, w, h)
                        runOnUiThread { result.success(true) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("COV_OPEN_ERR", e.message, null) }
                    }
                }
            }
            "covVideoFrameAt" -> {
                val t = call.argument<Double>("time") ?: 0.0
                bgExec.execute {
                    val bytes = try { covDecoder?.frameAt(t) } catch (_: Throwable) { null }
                    runOnUiThread { result.success(bytes) }
                }
            }
            "covVideoClose" -> {
                bgExec.execute {
                    try { covDecoder?.close() } catch (_: Throwable) {}
                    covDecoder = null
                    runOnUiThread { result.success(true) }
                }
            }
            // Isolated Video Frame Decoders dedicated to background Export Queue
            "expBgVideoOpen" -> {
                val path = call.argument<String>("path") ?: ""
                val w = call.argument<Int>("width") ?: 270
                val h = call.argument<Int>("height") ?: 480
                bgExec.execute {
                    try {
                        expBgDecoder?.close()
                        expBgDecoder = BgVideoDecoder(path, w, h)
                        runOnUiThread { result.success(true) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("EXP_BG_OPEN_ERR", e.message, null) }
                    }
                }
            }
            "expBgVideoFrameAt" -> {
                val t = call.argument<Double>("time") ?: 0.0
                bgExec.execute {
                    val bytes = try { expBgDecoder?.frameAt(t) } catch (_: Throwable) { null }
                    runOnUiThread { result.success(bytes) }
                }
            }
            "expBgVideoClose" -> {
                bgExec.execute {
                    try { expBgDecoder?.close() } catch (_: Throwable) {}
                    expBgDecoder = null
                    runOnUiThread { result.success(true) }
                }
            }
            "expCovVideoOpen" -> {
                val path = call.argument<String>("path") ?: ""
                val w = call.argument<Int>("width") ?: 540
                val h = call.argument<Int>("height") ?: 540
                bgExec.execute {
                    try {
                        expCovDecoder?.close()
                        expCovDecoder = BgVideoDecoder(path, w, h)
                        runOnUiThread { result.success(true) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("EXP_COV_OPEN_ERR", e.message, null) }
                    }
                }
            }
            "expCovVideoFrameAt" -> {
                val t = call.argument<Double>("time") ?: 0.0
                bgExec.execute {
                    val bytes = try { expCovDecoder?.frameAt(t) } catch (_: Throwable) { null }
                    runOnUiThread { result.success(bytes) }
                }
            }
            "expCovVideoClose" -> {
                bgExec.execute {
                    try { expCovDecoder?.close() } catch (_: Throwable) {}
                    expCovDecoder = null
                    runOnUiThread { result.success(true) }
                }
            }
            // Hardware Video Exporter
            "exportBegin" -> {
                val w = call.argument<Int>("width") ?: 720
                val h = call.argument<Int>("height") ?: 1280
                val fps = call.argument<Int>("fps") ?: 30
                val bitrate = call.argument<Int>("bitrate") ?: 4_000_000
                val sr = call.argument<Int>("sampleRate") ?: 44100
                val ch = call.argument<Int>("channels") ?: 2
                val pcmPath = call.argument<String>("pcmPath")
                val bgExport = call.argument<Boolean>("backgroundExport") ?: true
                val title = call.argument<String>("title") ?: "Mengekspor video"
                val outPath = call.argument<String>("outPath")
                    ?: File(cacheDir, "resonia_result_${System.currentTimeMillis()}.mp4").absolutePath

                bgExec.execute {
                    try {
                        exporter?.cancelled = true
                        exporter?.release()
                        val pcmFile = if (!pcmPath.isNullOrEmpty()) File(pcmPath) else null
                        val exp = HardwareVideoExporter(w, h, fps, bitrate, sr, ch, pcmFile, File(outPath))
                        exp.begin()
                        exporter = exp
                        exportUsesBackground = bgExport
                        exportTitle = title
                        if (bgExport) {
                            ExportService.start(this, title)
                        }
                        runOnUiThread { result.success(outPath) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("EXP_BEGIN_ERR", e.message, null) }
                    }
                }
            }
            "exportUpdateNotification" -> {
                val pct = call.argument<Int>("percent") ?: 0
                val title = call.argument<String>("title") ?: exportTitle
                val detail = call.argument<String>("detail") ?: "Ekspor berjalan di latar belakang"
                if (exportUsesBackground) {
                    ExportService.updateProgress(this, pct, title, detail)
                }
                result.success(true)
            }
            "requestNotificationPermission" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !hasPerm(Manifest.permission.POST_NOTIFICATIONS)) {
                    pendingNotifResult = result
                    ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF)
                } else {
                    result.success(true)
                }
            }
            "exportFrame" -> {
                val idx = call.argument<Int>("index") ?: 0
                val rgba = call.argument<ByteArray>("rgba")
                val exp = exporter
                if (exp == null || rgba == null) {
                    result.error("EXP_STATE", "Ekspor belum dimulai", null)
                    return
                }
                bgExec.execute {
                    try {
                        exp.pushFrame(idx, rgba)
                        runOnUiThread { result.success(true) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("EXP_FRAME_ERR", e.message, null) }
                    }
                }
            }
            "exportFinish" -> {
                val exp = exporter
                if (exp == null) {
                    result.error("EXP_STATE", "Ekspor belum dimulai", null)
                    return
                }
                val bgWasOn = exportUsesBackground
                val titleDone = exportTitle
                bgExec.execute {
                    try {
                        val size = exp.finish()
                        exp.release()
                        exporter = null
                        if (bgWasOn) {
                            ExportService.stop(this)
                            ExportService.showCompleted(this, "Ekspor selesai", "$titleDone berhasil dibuat")
                        }
                        runOnUiThread { result.success(size) }
                    } catch (e: Throwable) {
                        try { exp.release() } catch (_: Throwable) {}
                        exporter = null
                        if (bgWasOn) ExportService.stop(this)
                        runOnUiThread { result.error("EXP_FIN_ERR", e.message, null) }
                    }
                }
            }
            "exportCancel" -> {
                val exp = exporter
                exporter = null
                bgExec.execute {
                    exp?.cancelled = true
                    try { exp?.release() } catch (_: Exception) {}
                    ExportService.stop(this)
                    runOnUiThread { result.success(true) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun neededPerms(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(
                Manifest.permission.READ_MEDIA_AUDIO,
                Manifest.permission.READ_MEDIA_VIDEO,
                Manifest.permission.READ_MEDIA_IMAGES
            )
        } else if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE)
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
    }

    private fun hasPerm(p: String): Boolean =
        ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    private fun requestStoragePermission(result: MethodChannel.Result) {
        val perms = neededPerms()
        if (perms.all { hasPerm(it) }) {
            result.success(mapOf("granted" to true))
            return
        }
        pendingPermResult = result
        ActivityCompat.requestPermissions(this, perms, REQ_PERMS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_PERMS) {
            val res = pendingPermResult
            pendingPermResult = null
            val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                hasPerm(Manifest.permission.READ_MEDIA_AUDIO)
            } else {
                hasPerm(Manifest.permission.READ_EXTERNAL_STORAGE)
            }
            res?.success(mapOf("granted" to ok))
        } else if (requestCode == REQ_NOTIF) {
            val res = pendingNotifResult
            pendingNotifResult = null
            val ok = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || hasPerm(Manifest.permission.POST_NOTIFICATIONS)
            res?.success(ok)
        }
    }

    private fun pickExportFolder(result: MethodChannel.Result) {
        pendingFolderResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
            )
        }
        startActivityForResult(intent, REQ_FOLDER)
    }

    private fun pickSystemFile(kind: String, allowVideo: Boolean, result: MethodChannel.Result) {
        pendingFileResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = when (kind) {
                "image" -> "image/*"
                "live" -> "image/*"
                "video" -> "video/*"
                else -> if (allowVideo) "*/*" else "audio/*"
            }
            if (kind == "live") {
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/gif", "image/webp", "image/jpeg"))
            } else if (kind == "audio" && allowVideo) {
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "video/*"))
            }
        }
        startActivityForResult(intent, REQ_FILE)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_FILE) {
            val res = pendingFileResult
            pendingFileResult = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                res?.success(null)
                return
            }
            bgExec.execute {
                try {
                    val info = MediaNativeHelper.stageAnyUri(this, uri)
                    runOnUiThread { res?.success(info) }
                } catch (e: Exception) {
                    runOnUiThread { res?.error("PICK_ERR", e.message, null) }
                }
            }
            return
        }
        if (requestCode == REQ_FOLDER) {
            val res = pendingFolderResult
            pendingFolderResult = null
            val treeUri = data?.data
            if (resultCode != Activity.RESULT_OK || treeUri == null) {
                res?.success(mapOf("picked" to false))
                return
            }
            try {
                MediaNativeHelper.saveCustomTreeUri(this, treeUri)
                res?.success(mapOf("picked" to true, "treeUri" to treeUri.toString()))
            } catch (e: Exception) {
                res?.error("FOLDER_ERR", e.message, null)
            }
        }
    }

    override fun onDestroy() {
        exporter?.cancelled = true
        try { exporter?.release() } catch (_: Exception) {}
        try { bgDecoder?.close() } catch (_: Exception) {}
        try { covDecoder?.close() } catch (_: Exception) {}
        try { expBgDecoder?.close() } catch (_: Exception) {}
        try { expCovDecoder?.close() } catch (_: Exception) {}
        bgExec.shutdownNow()
        super.onDestroy()
    }
}
