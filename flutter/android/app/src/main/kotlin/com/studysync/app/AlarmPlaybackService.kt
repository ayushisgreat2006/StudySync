package com.studysync.app

import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock

/** One player per alarm. A removed custom tone falls back to a system sound. */
class AlarmAudio(private val context: Context) {
    private var current: MediaPlayer? = null

    fun play(selected: String?, unavailable: () -> Unit = {}) {
        stop()
        val tones = listOfNotNull(
            selected?.let { Uri.parse(it) },
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        ).distinct().iterator()
        fun attempt() {
            stop()
            if (!tones.hasNext()) return unavailable()
            val uri = tones.next()
            try {
                val player = MediaPlayer()
                current = player
                player.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
                player.setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                player.setOnPreparedListener {
                    if (current === it) {
                        try { it.isLooping = true; it.start() } catch (_: IllegalStateException) { attempt() }
                    }
                }
                player.setOnErrorListener { failed, _, _ ->
                    if (current === failed) attempt()
                    true
                }
                player.setDataSource(context, uri)
                player.prepareAsync()
            } catch (_: Exception) {
                attempt()
            }
        }
        attempt()
    }

    fun stop() {
        val old = current
        current = null
        old?.release()
    }
}

class AlarmPlaybackService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val audio by lazy { AlarmAudio(applicationContext) }
    private var alarmId: String? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getStringExtra("id") ?: return START_NOT_STICKY
        val deadline = intent.getLongExtra("deadline", 0)
        val remaining = deadline - SystemClock.elapsedRealtime()
        if (!CallNotice.current(id) || remaining <= 0) {
            if (alarmId == null) stopSelfResult(startId)
            return START_NOT_STICKY
        }
        handler.removeCallbacksAndMessages(null)
        alarmId = id
        fun fallback() {
            stopForeground(STOP_FOREGROUND_REMOVE)
            CallNotice.fallback(this, id, deadline)
            stopSelfResult(startId)
        }
        try {
            startForeground(7021, CallNotice.notification(this, id, remaining, false))
        } catch (_: RuntimeException) {
            fallback()
            return START_NOT_STICKY
        }
        handler.postDelayed({ CallNotice.cancel(this, id) }, remaining)
        val selected = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .getString("flutter.alarm_tone_uri", null)
        audio.play(selected) { fallback() }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        audio.stop()
        super.onDestroy()
    }
}
