package com.studysync.app

import android.media.MediaPlayer
import android.media.RingtoneManager
import android.app.AppOpsManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val secureChannel = "studysync/secure"
    private val alarmChannel = "studysync/alarm"
    private var mediaPlayer: MediaPlayer? = null
    private var attachments: Attachments? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        attachments?.onResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        attachments = Attachments(this, flutterEngine.dartExecutor.binaryMessenger)
        CallNotice.bind(this, flutterEngine.dartExecutor.binaryMessenger)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, secureChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(true)
                }
                "disable" -> {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        val appsChannel = "studysync/apps"
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appsChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledApps" -> {
                    val pm = packageManager
                    val apps = pm.getInstalledApplications(PackageManager.GET_META_DATA)
                        .filter { (it.flags and ApplicationInfo.FLAG_SYSTEM) == 0 || pm.getLaunchIntentForPackage(it.packageName) != null }
                        .map { ai ->
                            mapOf(
                                "name" to (pm.getApplicationLabel(ai).toString()),
                                "package" to ai.packageName,
                            )
                        }
                        .sortedBy { (it["name"] as String).lowercase() }
                    result.success(apps)
                }
                "getAllowed" -> {
                    val prefs = getSharedPreferences(AppBlockerService.PREFS, Context.MODE_PRIVATE)
                    result.success(prefs.getStringSet(AppBlockerService.ALLOWED, emptySet())?.toList())
                }
                "setAllowed" -> {
                    val list = call.argument<List<String>>("packages") ?: emptyList()
                    val prefs = getSharedPreferences(AppBlockerService.PREFS, Context.MODE_PRIVATE)
                    prefs.edit().putStringSet(AppBlockerService.ALLOWED, list.toSet()).apply()
                    result.success(true)
                }
                "hasUsagePermission" -> {
                    val appOps = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
                    val mode = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                        appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, android.os.Process.myUid(), packageName)
                    } else {
                        appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, android.os.Process.myUid(), packageName)
                    }
                    result.success(mode == AppOpsManager.MODE_ALLOWED)
                }
                "requestUsagePermission" -> {
                    startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                    result.success(true)
                }
                "startBlocking" -> {
                    val i = Intent(this, AppBlockerService::class.java)
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                    result.success(true)
                }
                "stopBlocking" -> {
                    val i = Intent(this, AppBlockerService::class.java).apply { action = AppBlockerService.ACTION_STOP }
                    startService(i)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, alarmChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    stopAlarm()
                    val uriStr = call.argument<String>("uri")
                    val uri = if (uriStr != null) android.net.Uri.parse(uriStr)
                        else RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    mediaPlayer = MediaPlayer().apply {
                        setAudioAttributes(android.media.AudioAttributes.Builder()
                            .setUsage(android.media.AudioAttributes.USAGE_ALARM)
                            .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                        setDataSource(applicationContext, uri)
                        isLooping = true
                        setVolume(1.0f, 1.0f)
                        setOnPreparedListener { if (mediaPlayer === it) it.start() }
                        setOnErrorListener { player, _, _ ->
                            if (mediaPlayer === player) stopAlarm()
                            true
                        }
                        prepareAsync()
                    }
                    result.success(true)
                }
                "stop" -> {
                    stopAlarm()
                    result.success(true)
                }
                "getRingtones" -> {
                    val list = mutableListOf<Map<String, String>>()
                    val manager = RingtoneManager(applicationContext)
                    manager.setType(RingtoneManager.TYPE_ALARM)
                    val cursor = manager.cursor
                    while (cursor.moveToNext()) {
                        val title = cursor.getString(RingtoneManager.TITLE_COLUMN_INDEX)
                        val uri = manager.getRingtoneUri(cursor.position)
                        list.add(mapOf("title" to title, "uri" to uri.toString()))
                    }
                    cursor.close()
                    result.success(list)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun stopAlarm() {
        val previous = mediaPlayer
        mediaPlayer = null
        previous?.release()
    }

    override fun onDestroy() {
        CallNotice.detach();
        stopAlarm()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CallNotice.handle(this, intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        CallNotice.handle(this, intent)
    }

    override fun onResume() {
        super.onResume()
        CallNotice.visible = true
    }

    override fun onPause() {
        CallNotice.visible = false
        super.onPause()
    }
}
