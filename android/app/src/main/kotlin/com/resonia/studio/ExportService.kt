package com.resonia.studio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class ExportService : Service() {
    companion object {
        private const val CHANNEL_ID = "resonia_export"
        private const val DONE_CHANNEL_ID = "resonia_export_done"
        private const val NOTIF_ID = 1201
        private const val DONE_NOTIF_ID = 1202
        private const val ACTION_START = "com.resonia.studio.EXPORT_START"
        private const val ACTION_PROGRESS = "com.resonia.studio.EXPORT_PROGRESS"
        private const val EXTRA_PERCENT = "percent"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_DETAIL = "detail"

        @Volatile
        private var startedAt = 0L

        @Volatile
        private var active = false

        fun start(context: Context, title: String = "Mengekspor video") {
            try {
                startedAt = System.currentTimeMillis()
                active = true
                val i = Intent(context, ExportService::class.java).apply {
                    action = ACTION_START
                    putExtra(EXTRA_TITLE, title)
                    putExtra(EXTRA_PERCENT, 0)
                    putExtra(EXTRA_DETAIL, "Menyiapkan ekspor · 0%")
                }
                ContextCompat.startForegroundService(context, i)
            } catch (_: Throwable) {
            }
        }

        fun updateProgress(context: Context, percent: Int, title: String, detail: String) {
            if (!active) return
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                ensureChannels(nm)
                val n = buildProgressNotification(context, percent.coerceIn(0, 100), title, detail)
                nm.notify(NOTIF_ID, n)
            } catch (_: Throwable) {
            }
        }

        fun showCompleted(context: Context, title: String, detail: String) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                ensureChannels(nm)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
                val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                val pi = if (launch != null) PendingIntent.getActivity(context, 1, launch, flags) else null
                val n = NotificationCompat.Builder(context, DONE_CHANNEL_ID)
                    .setContentTitle(title)
                    .setContentText(detail)
                    .setSmallIcon(android.R.drawable.stat_sys_download_done)
                    .setAutoCancel(true)
                    .apply { if (pi != null) setContentIntent(pi) }
                    .build()
                nm.notify(DONE_NOTIF_ID, n)
            } catch (_: Throwable) {
            }
        }

        fun stop(context: Context) {
            active = false
            val wait = maxOf(0L, 600L - (System.currentTimeMillis() - startedAt))
            val r = Runnable {
                try {
                    context.stopService(Intent(context, ExportService::class.java))
                } catch (_: Throwable) {
                }
            }
            if (wait == 0L) r.run() else Handler(Looper.getMainLooper()).postDelayed(r, wait)
        }

        private fun ensureChannels(nm: NotificationManager) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                    nm.createNotificationChannel(
                        NotificationChannel(CHANNEL_ID, "Progres ekspor", NotificationManager.IMPORTANCE_LOW)
                    )
                }
                if (nm.getNotificationChannel(DONE_CHANNEL_ID) == null) {
                    nm.createNotificationChannel(
                        NotificationChannel(DONE_CHANNEL_ID, "Ekspor selesai", NotificationManager.IMPORTANCE_DEFAULT)
                    )
                }
            }
        }

        private fun buildProgressNotification(
            context: Context,
            percent: Int,
            title: String,
            detail: String
        ): Notification {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val pi = if (launch != null) PendingIntent.getActivity(context, 0, launch, flags) else null

            return NotificationCompat.Builder(context, CHANNEL_ID)
                .setContentTitle("$title · $percent%")
                .setContentText(detail)
                .setSmallIcon(android.R.drawable.stat_sys_upload)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setProgress(100, percent, percent <= 0)
                .apply { if (pi != null) setContentIntent(pi) }
                .build()
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (nm != null) ensureChannels(nm)

        val pct = intent?.getIntExtra(EXTRA_PERCENT, 0) ?: 0
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Mengekspor video"
        val detail = intent?.getStringExtra(EXTRA_DETAIL) ?: "Menyiapkan ekspor · $pct%"
        val n = buildProgressNotification(this, pct, title, detail)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIF_ID, n)
            }
        } catch (_: Throwable) {
            stopSelf()
            return START_NOT_STICKY
        }

        acquireWakeLock()
        return START_NOT_STICKY
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "resonia:export_wl").apply {
                setReferenceCounted(false)
                acquire(30L * 60L * 1000L)
            }
        } catch (_: Throwable) {
        }
    }

    override fun onDestroy() {
        active = false
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Throwable) {}
        wakeLock = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
