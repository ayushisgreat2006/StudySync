package com.studysync.app

import android.app.*
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object CallNotice {
    @Volatile var visible = false
    @Volatile private var activeId: String? = null
    @Volatile private var deadline = 0L
    fun current(id: String) = activeId == id && SystemClock.elapsedRealtime() < deadline
    private var channel: MethodChannel? = null
    @Volatile private var stoppedId: String? = null
    private var pending: Map<String, String>? = null

    fun bind(activity: Activity, messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "studysync/callNotice").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "token" -> PushToken.load(result)
                    "pending" -> {
                        result.success(pending)
                        pending = null
                    }
                    "background" -> {
                        if (!visible) show(activity, call.arguments as String, 45000)
                        result.success(null)
                    }
                    "cancel" -> {
                        cancel(activity, call.arguments as String)
                        result.success(null)
                    }
                    "lockScreen" -> {
                        val enabled = call.arguments == true
                        if (Build.VERSION.SDK_INT >= 27) {
                            activity.setShowWhenLocked(enabled)
                            activity.setTurnScreenOn(enabled)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    fun handle(context: Context, intent: Intent?) {
        val id = intent?.getStringExtra("alarmId") ?: return
        if (!id.matches(Regex("[a-f0-9]{24}"))) return
        val expected = context.getSharedPreferences("calls", Context.MODE_PRIVATE).getString("notice", null)
        if (expected == null || expected != intent.getStringExtra("notice")) return
        intent.removeExtra("alarmId")
        if (intent.action == "dismiss") cancel(context, id)
        pending = mapOf("callId" to id, "action" to (intent.action ?: "open"))
        channel?.invokeMethod("incoming", null)
    }

    @Synchronized fun cancel(context: Context, id: String) {
        stoppedId = id
        if (activeId == id) {
            activeId = null
            context.stopService(Intent(context, AlarmPlaybackService::class.java))
        }
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(id, 1)
    }

    @Synchronized fun show(context: Context, id: String, remaining: Long) {
        if (id == stoppedId || current(id) || remaining <= 0) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!androidx.core.app.NotificationManagerCompat.from(context).areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 26 && listOf("partner_alarm", "alarm_playback").any {
                manager.getNotificationChannel(it)?.importance == NotificationManager.IMPORTANCE_NONE
            }) return
        activeId?.let { cancel(context, it) }
        deadline = SystemClock.elapsedRealtime() + remaining.coerceAtMost(45000)
        activeId = id
        val service = Intent(context, AlarmPlaybackService::class.java)
            .putExtra("id", id).putExtra("deadline", deadline)
        try {
            ContextCompat.startForegroundService(context, service)
        } catch (_: RuntimeException) {
            // Android can decline background starts, e.g. a downgraded push.
            fallback(context, id, deadline)
        }
    }

    @Synchronized fun fallback(context: Context, id: String, until: Long) {
        val remaining = until - SystemClock.elapsedRealtime()
        if (!current(id) || remaining <= 0) return
        try {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(id, 1, notification(context, id, remaining, true))
        } catch (_: SecurityException) { }
    }

    fun notification(context: Context, id: String, remaining: Long, audible: Boolean): Notification {
        val channelId = if (audible) "partner_alarm" else "alarm_playback"

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val nonce = java.util.UUID.randomUUID().toString()
        context.getSharedPreferences("calls", Context.MODE_PRIVATE).edit().putString("notice", nonce).apply()
        val sound = if (audible) RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM) else null
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(channelId, if (audible) "Study alarms" else "Ringing alarms", NotificationManager.IMPORTANCE_HIGH)
            channel.setSound(sound, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            channel.enableVibration(true)
            manager.createNotificationChannel(channel)
        }
        fun action(name: String) = PendingIntent.getActivity(context, id.hashCode(),
            Intent(context, MainActivity::class.java).setAction(name).putExtra("alarmId", id).putExtra("notice", nonce)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = action("open")
        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(android.text.format.DateFormat.getTimeFormat(context).format(java.util.Date()))
            .setContentText(context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.alarm_name", "Study alarm"))
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setSound(sound)
            .setFullScreenIntent(open, true)
            .setContentIntent(open)
            .addAction(android.R.drawable.ic_delete, "Dismiss", action("dismiss"))
            .setTimeoutAfter(remaining)
            .setOngoing(true).build()
        if (audible) notification.flags = notification.flags or Notification.FLAG_INSISTENT
        return notification
    }
}
