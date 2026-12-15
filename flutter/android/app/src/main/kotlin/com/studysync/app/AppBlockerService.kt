package com.studysync.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log

class AppBlockerService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var running = false

    override fun onCreate() {
        super.onCreate()
        startForeground(9001, buildNotification())
        Log.d("AppBlocker", "service created")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        handler.post(checkRunnable)
        Log.d("AppBlocker", "started")
        return START_STICKY
    }

    private val checkRunnable = object : Runnable {
        override fun run() {
            if (!running) return
            try {
                val current = foregroundPackage()
                Log.d("AppBlocker", "fg=$current")
                if (current != null && current != packageName && current != "com.android.systemui" && !isAllowed(current)) {
                    Log.d("AppBlocker", "blocking $current")
                    val i = Intent(this@AppBlockerService, MainActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    }
                    try { startActivity(i) } catch (e: Exception) { Log.e("AppBlocker", "startActivity failed", e) }
                    // Fallback: high-priority notification with full-screen intent.
                    val pi = PendingIntent.getActivity(this@AppBlockerService, 1, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    val n = Notification.Builder(this@AppBlockerService, "blocker")
                        .setContentTitle("Focus mode")
                        .setContentText("Return to StudySync")
                        .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                        .setPriority(Notification.PRIORITY_HIGH)
                        .setCategory(Notification.CATEGORY_ALARM)
                        .setFullScreenIntent(pi, true)
                        .setAutoCancel(true)
                        .build()
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    nm.notify(9002, n)
                }
            } catch (e: Exception) {
                Log.e("AppBlocker", "err", e)
            }
            handler.postDelayed(this, 1000)
        }
    }

    private fun foregroundPackage(): String? {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val now = System.currentTimeMillis()
        val stats = usm.queryUsageStats(UsageStatsManager.INTERVAL_BEST, now - 60_000, now)
        if (stats.isNullOrEmpty()) {
            Log.d("AppBlocker", "no usage stats (permission?)")
            return null
        }
        val recent = stats.filter { it.lastTimeUsed >= now - 10_000 }
        val pick = (if (recent.isNotEmpty()) recent else stats).maxByOrNull { it.lastTimeUsed }
        return pick?.packageName
    }

    private fun isAllowed(pkg: String): Boolean {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val allowed = prefs.getStringSet(ALLOWED, emptySet()) ?: emptySet()
        return allowed.contains(pkg)
    }

    private fun buildNotification(): Notification {
        val channelId = "blocker"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(channelId) == null) {
                nm.createNotificationChannel(NotificationChannel(channelId, "Focus mode", NotificationManager.IMPORTANCE_LOW))
            }
        }
        val pi = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, channelId)
            .setContentTitle("Focus mode")
            .setContentText("Only allowed apps can be used")
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        running = false
        handler.removeCallbacks(checkRunnable)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val PREFS = "allowed_apps"
        const val ALLOWED = "allowed_set"
        const val ACTION_STOP = "stop"
    }
}
