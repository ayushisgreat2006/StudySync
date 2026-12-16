package com.studysync.app

import io.flutter.plugin.common.MethodChannel

// Disabled in the manifest for builds without Firebase.
class AlarmPushService : android.app.Service() {
    override fun onBind(intent: android.content.Intent): android.os.IBinder? = null
}

object PushToken {
    fun load(result: MethodChannel.Result) = result.success(null)
}
