package com.orbixa.orbixa

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val channelName = "com.orbixa/platform"
    private val keystoreAlias = "com.orbixa.credentials.aes"
    private val downloadExecutor = Executors.newFixedThreadPool(2)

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
                        val encrypted = encryptWithKeystore(secret)
                        val prefs = getSharedPreferences("orbixa_credentials", Context.MODE_PRIVATE)
                        prefs.edit().putString("cred_$sourceId", encrypted).apply()
                        result.success(null)
                    }
                    "readSourceCredential" -> {
                        val sourceId = call.argument<String>("sourceId") ?: ""
                        val prefs = getSharedPreferences("orbixa_credentials", Context.MODE_PRIVATE)
                        val stored = prefs.getString("cred_$sourceId", null)
                        result.success(stored?.let { decryptWithKeystore(it) })
                    }
                    "scheduleBackgroundDownload" -> {
                        val url = call.argument<String>("url")
                        val dest = call.argument<String>("destinationPath")
                        if (url == null || dest == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val parsed = Uri.parse(url)
                        val destFile = File(dest)
                        if (!isSafeRemoteHttpsUri(parsed) || !isPathInsideAppSandbox(destFile)) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        downloadExecutor.execute {
                            try {
                                destFile.parentFile?.mkdirs()
                                val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                                    instanceFollowRedirects = false
                                    connectTimeout = 10_000
                                    readTimeout = 20_000
                                }
                                conn.inputStream.use { input ->
                                    destFile.outputStream().use { out -> input.copyTo(out) }
                                }
                            } catch (_: Exception) {
                                // Best-effort background fetch; UI queue tracks authoritative state.
                            }
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isPathInsideAppSandbox(file: File): Boolean {
        val canonical = file.canonicalPath
        val filesRoot = filesDir.canonicalPath + File.separator
        val cacheRoot = cacheDir.canonicalPath + File.separator
        return canonical.startsWith(filesRoot) || canonical.startsWith(cacheRoot)
    }

    private fun isSafeRemoteHttpsUri(uri: Uri): Boolean {
        if (!"https".equals(uri.scheme, ignoreCase = true)) return false
        val host = uri.host?.lowercase() ?: return false
        val bareHost = host.removePrefix("[").removeSuffix("]")
        if (bareHost.isEmpty() ||
            bareHost == "localhost" ||
            bareHost.endsWith(".localhost") ||
            bareHost.endsWith(".local") ||
            bareHost == "::1" ||
            bareHost.startsWith("fc") ||
            bareHost.startsWith("fd") ||
            bareHost.startsWith("fe80:")
        ) {
            return false
        }
        val ipv4 = Regex("""^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$""").matchEntire(bareHost)
        if (ipv4 != null) {
            val a = ipv4.groupValues[1].toIntOrNull() ?: return false
            val b = ipv4.groupValues[2].toIntOrNull() ?: return false
            if (a == 10 || a == 127 || a == 0) return false
            if (a == 169 && b == 254) return false
            if (a == 172 && b in 16..31) return false
            if (a == 192 && b == 168) return false
            if (a == 100 && b in 64..127) return false
        }
        return true
    }

    private fun getOrCreateKeystoreKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = ks.getEntry(keystoreAlias, null) as? KeyStore.SecretKeyEntry
        if (existing != null) return existing.secretKey

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore"
        )
        val spec = KeyGenParameterSpec.Builder(
            keystoreAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun encryptWithKeystore(plaintext: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKeystoreKey())
        val iv = Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
        val ciphertext = Base64.encodeToString(
            cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8)),
            Base64.NO_WRAP
        )
        return "$iv:$ciphertext"
    }

    private fun decryptWithKeystore(encoded: String): String? {
        return try {
            val parts = encoded.split(":")
            if (parts.size != 2) return null
            val iv = Base64.decode(parts[0], Base64.NO_WRAP)
            val data = Base64.decode(parts[1], Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                getOrCreateKeystoreKey(),
                GCMParameterSpec(128, iv)
            )
            String(cipher.doFinal(data), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    private fun exportMediaStore(localPath: String, mimeType: String): Boolean {
        val file = File(localPath)
        if (!file.exists() || !isPathInsideAppSandbox(file)) return false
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
