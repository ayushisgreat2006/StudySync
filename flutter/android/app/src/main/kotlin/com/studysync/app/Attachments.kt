package com.studysync.app

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

class Attachments(private val activity: Activity, messenger: BinaryMessenger) {
    private val limit = 10 * 1024 * 1024 - 64
    private val request = 8042
    private var pending: MethodChannel.Result? = null
    private val opened = File(activity.cacheDir, "opened")

    init {
        opened.listFiles()?.forEach { if (it.lastModified() < System.currentTimeMillis() - 3600000) it.delete() }
        MethodChannel(messenger, "studysync/attachments").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> {
                    if (pending != null) {
                        result.error("busy", "Picker is already open", null)
                    } else {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = call.argument<String>("mime") ?: "*/*"
                        }
                        try {
                            pending = result
                            activity.startActivityForResult(intent, request)
                        } catch (_: Exception) {
                            pending = null
                            result.error("picker", "Cannot open document picker", null)
                        }
                    }
                }
                "sticker" -> worker(result) { sticker(call.arguments as ByteArray) }
                "open" -> {
                    val data = call.argument<ByteArray>("bytes")!!
                    val mime = call.argument<String>("mime")!!
                    val safe = if (mime.matches(Regex("(audio|video)/[a-zA-Z0-9.+_-]+|application/pdf|text/plain"))) mime else "application/octet-stream"
                    thread {
                        try {
                            opened.mkdirs()
                            val file = File.createTempFile("attachment", ".bin", opened)
                            file.writeBytes(data)
                            val uri = FileProvider.getUriForFile(activity, activity.packageName + ".attachments", file)
                            activity.runOnUiThread {
                                try {
                                    activity.startActivity(Intent.createChooser(Intent(Intent.ACTION_VIEW).apply {
                                        setDataAndType(uri, safe)
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    }, "Open attachment"))
                                    result.success(null)
                                } catch (_: Exception) {
                                    result.error("viewer", "No compatible viewer", null)
                                }
                            }
                        } catch (_: Exception) {
                            activity.runOnUiThread { result.error("file", "Cannot open attachment", null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun worker(result: MethodChannel.Result, action: () -> Any) {
        thread {
            try {
                val value = action()
                activity.runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("file", e.message ?: "Cannot read file", null) }
            }
        }
    }

    fun onResult(code: Int, status: Int, intent: Intent?) {
        if (code != request) return
        val result = pending ?: return
        pending = null
        val uri = intent?.data
        if (status != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        worker(result) {
            val resolver = activity.contentResolver
            val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: "Attachment"
            val bytes = ByteArrayOutputStream()
            requireNotNull(resolver.openInputStream(uri)).use { input ->
                val buffer = ByteArray(65536)
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    require(bytes.size() + n <= limit) { "Please select a file smaller than 10 MB" }
                    bytes.write(buffer, 0, n)
                }
            }
            require(bytes.size() > 0) { "Empty file" }
            mapOf("name" to name.take(140), "mime" to (resolver.getType(uri) ?: "application/octet-stream"), "bytes" to bytes.toByteArray())
        }
    }

    @Suppress("DEPRECATION")
    private fun sticker(input: ByteArray): ByteArray {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(input, 0, input.size, options)
        require(options.outWidth > 0 && options.outHeight > 0) { "Choose an image" }
        options.inJustDecodeBounds = false
        while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize.coerceAtLeast(1) > 768) {
            options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
        }
        val original = requireNotNull(BitmapFactory.decodeByteArray(input, 0, input.size, options))
        try {
            for (side in listOf(384, 256, 160)) {
                val ratio = minOf(1.0, side.toDouble() / maxOf(original.width, original.height))
                val scaled = Bitmap.createScaledBitmap(original, maxOf(1, (original.width * ratio).toInt()), maxOf(1, (original.height * ratio).toInt()), true)
                val output = ByteArrayOutputStream()
                scaled.compress(Bitmap.CompressFormat.WEBP, 80, output)
                if (scaled !== original) scaled.recycle()
                if (output.size() in 1..49152) return output.toByteArray()
            }
            error("Image too complex for a sticker")
        } finally { original.recycle() }
    }
}
