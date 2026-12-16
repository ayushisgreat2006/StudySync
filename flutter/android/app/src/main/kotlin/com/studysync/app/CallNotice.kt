package com.studysync.app

import android.app.*
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object CallNotice {
    @Volatile var visible = false
    private const val channelId = "partner_alarm"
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
        cancel(context, id)
        pending = mapOf("callId" to id, "action" to (intent.action ?: "open"))
        channel?.invokeMethod("incoming", null)
    }

    fun cancel(context: Context, id: String) {
        stoppedId = id
        context.getSystemService(NotificationManager::class.java).cancel(id, 1)
    }

    fun show(context: Context, id: String, remaining: Long) {
        if (id == stoppedId) return
        val manager = context.getSystemService(NotificationManager::class.java)
        val nonce = java.util.UUID.randomUUID().toString()
        context.getSharedPreferences("calls", Context.MODE_PRIVATE).edit().putString("notice", nonce).apply()
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(channelId, "Study partner calls", NotificationManager.IMPORTANCE_HIGH)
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
            .setSmallIcon(android.R.drawable.sym_call_incoming)
            .setContentTitle("Study partner calling")
            .setContentText("Tap to answer or dismiss")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setSound(sound)
            .setFullScreenIntent(open, true)
            .setContentIntent(open)
            .addAction(android.R.drawable.ic_delete, "Dismiss", action("dismiss"))
            .setTimeoutAfter(remaining)
            .setAutoCancel(true).build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        try { manager.notify(id, 1, notification) } catch (_: SecurityException) { }
    }
}
