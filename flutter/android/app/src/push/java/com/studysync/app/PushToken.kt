package com.studysync.app

import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.MethodChannel

object PushToken {
    fun load(result: MethodChannel.Result) {
        FirebaseMessaging.getInstance().token.addOnCompleteListener {
            result.success(if (it.isSuccessful) it.result else null)
        }
    }
}

class AlarmPushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val id = message.data["callId"] ?: return
        if (!id.matches(Regex("[a-f0-9]{24}"))) return
        when (message.data["type"]) {
            "alarm_call" -> {
                val remaining = message.sentTime + 45000 - System.currentTimeMillis()
                if (remaining > 0 && !CallNotice.visible) {
                    CallNotice.show(this, id, remaining.coerceAtMost(45000))
                }
            }
            "alarm_stop" -> CallNotice.cancel(this, id)
        }
    }
}
