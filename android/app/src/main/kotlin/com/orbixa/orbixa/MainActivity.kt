package com.orbixa.orbixa

import android.app.DownloadManager
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.orbixa/platform"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exportToGallery" -> {
                        val localPath = call.argument<String>("localPath")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (localPath == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(exportMediaStore(localPath, mimeType))
                    }
                    "saveSourceCredential" -> {
                        val sourceId = call.argument<String>("sourceId") ?: ""
                        val secret = call.argument<String>("secret") ?: ""
                        val prefs = getSharedPreferences("orbixa_credentials", Context.MODE_PRIVATE)
                        prefs.edit().putString("cred_$sourceId", secret).apply()
                        result.success(null)
                    }
                    "readSourceCredential" -> {
                        val sourceId = call.argument<String>("sourceId") ?: ""
                        val prefs = getSharedPreferences("orbixa_credentials", Context.MODE_PRIVATE)
                        result.success(prefs.getString("cred_$sourceId", null))
                    }
                    "scheduleBackgroundDownload" -> {
                        val url = call.argument<String>("url")
                        val dest = call.argument<String>("destinationPath")
                        if (url == null || dest == null || !url.startsWith("https://")) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                        val request = DownloadManager.Request(Uri.parse(url))
                            .setAllowedOverMetered(true)
                            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                            .setDestinationUri(Uri.fromFile(File(dest)))
                        dm.enqueue(request)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun exportMediaStore(localPath: String, mimeType: String): Boolean {
        val file = File(localPath)
        if (!file.exists()) return false
        return try {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "Pictures/Orbixa")
                }
            }
            val collection = if (mimeType.startsWith("video/")) {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            val uri = contentResolver.insert(collection, values) ?: return false
            contentResolver.openOutputStream(uri)?.use { out ->
                file.inputStream().use { input -> input.copyTo(out) }
            }
            true
        } catch (_: Exception) {
            false
        }
    }
}
