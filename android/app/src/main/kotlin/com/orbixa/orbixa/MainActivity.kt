package com.orbixa.orbixa

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Display
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.TypedValue
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val channelName = "com.orbixa/platform"
    private val keystoreAlias = "com.orbixa.credentials.aes"
    private val requestPickDirectory = 4107
    private val requestOpenTextFile = 4109
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingImportResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighestRefreshRate()
    }

    /// Puts back the system's own window background once Flutter covers it. Until
    /// then the window has the dark color of the opening splash.
    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        val background = TypedValue()
        if (theme.resolveAttribute(android.R.attr.colorBackground, background, true)) {
            window.setBackgroundDrawable(ColorDrawable(background.data))
        }
    }

    /// Asks the panel for its fastest mode. Pixel 10 Pro XL is 120 Hz.
    /// This uses the platform display API, so it works on GrapheneOS.
    private fun requestHighestRefreshRate() {
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
            val current: Display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display ?: return
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            }
            val fastest = current.supportedModes.maxByOrNull { it.refreshRate } ?: return
            window.attributes = window.attributes.apply {
                preferredDisplayModeId = fastest.modeId
            }
        } catch (_: Exception) {
            // A missing display must not take down launch on GrapheneOS.
        }
    }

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
                    "pickDownloadLocation" -> {
                        if (pendingPickResult != null) {
                            pendingPickResult?.success(null)
                            pendingPickResult = null
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                            )
                        }
                        startActivityForResult(intent, requestPickDirectory)
                    }
                    "exportTextFile" -> {
                        val filename = call.argument<String>("filename")
                        val contents = call.argument<String>("contents")
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        if (filename.isNullOrBlank() || contents == null) {
                            result.success("failed")
                            return@setMethodCallHandler
                        }
                        result.success(shareTextFile(filename, contents, mimeType))
                    }
                    "importTextFile" -> {
                        if (pendingImportResult != null) {
                            pendingImportResult?.success(null)
                            pendingImportResult = null
                        }
                        pendingImportResult = result
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(mimeType, "text/plain", "application/octet-stream"))
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivityForResult(intent, requestOpenTextFile)
                    }
                    "saveToCustomLocation" -> {
                        val localPath = call.argument<String>("localPath")
                        val filename = call.argument<String>("filename")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val destinationUri = call.argument<String>("destinationUri")
                        if (localPath == null || filename == null || destinationUri == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(
                            saveFileToTreeUri(localPath, filename, mimeType, destinationUri)
                        )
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
                    "getAppVersion" -> {
                        result.success(readAppVersion())
                    }
                    "openExternalUrl" -> {
                        val rawUrl = call.argument<String>("url") ?: ""
                        result.success(openExternalUrl(rawUrl))
                    }
                    "shareLink" -> {
                        val url = call.argument<String>("url") ?: ""
                        result.success(shareLink(url))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun readAppVersion(): String? {
        return try {
            val info = packageManager.getPackageInfo(packageName, 0)
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            "${info.versionName}+$versionCode"
        } catch (_: Exception) {
            null
        }
    }

    private fun openExternalUrl(rawUrl: String): Boolean {
        return try {
            val uri = Uri.parse(rawUrl)
            val scheme = uri.scheme?.lowercase() ?: return false
            if (scheme != "https" && scheme != "http") return false
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == requestPickDirectory) {
            val callback = pendingPickResult
            pendingPickResult = null
            if (callback == null) return

            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                callback.success(null)
                return
            }

            try {
                val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                contentResolver.takePersistableUriPermission(uri, flags)
            } catch (_: Exception) {
                // Best-effort persistable permission; some providers grant temporary access.
            }

            val label = extractTreeLabel(uri)
            callback.success(mapOf("uri" to uri.toString(), "label" to label))
            return
        }

        if (requestCode == requestOpenTextFile) {
            val callback = pendingImportResult
            pendingImportResult = null
            if (callback == null) return
            if (resultCode != Activity.RESULT_OK) {
                callback.success(null)
                return
            }
            val uri = data?.data
            if (uri == null) {
                callback.success(null)
                return
            }
            callback.success(readTextUri(uri))
        }
    }

    private fun shareLink(url: String): Boolean {
        if (url.isBlank()) return false
        return try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, url)
            }
            startActivity(Intent.createChooser(send, null))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun shareTextFile(filename: String, contents: String, mimeType: String): String {
        return try {
            val safeName = File(filename).name.ifEmpty { "orbixa-vault.json" }
            val outFile = File(cacheDir, safeName)
            outFile.writeText(contents, StandardCharsets.UTF_8)
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                outFile
            )
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, safeName)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, "Share Portable Vault"))
            "shared"
        } catch (_: Exception) {
            "failed"
        }
    }

    private fun readTextUri(uri: Uri): String? {
        return try {
            contentResolver.openInputStream(uri)?.use { input ->
                BufferedReader(InputStreamReader(input, StandardCharsets.UTF_8)).use { reader ->
                    reader.readText()
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun extractTreeLabel(uri: Uri): String {
        return try {
            val docId = DocumentsContract.getTreeDocumentId(uri)
            val cleaned = docId.substringAfter(':', docId)
            cleaned.ifEmpty { uri.lastPathSegment ?: uri.toString() }
        } catch (_: Exception) {
            uri.lastPathSegment ?: uri.toString()
        }
    }

    private fun saveFileToTreeUri(
        localPath: String,
        filename: String,
        mimeType: String,
        destinationUri: String,
    ): Boolean {
        val file = File(localPath)
        if (!file.exists() || !isPathInsideAppSandbox(file)) return false
        return try {
            val treeUri = Uri.parse(destinationUri)
            val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
            val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
            val safeName = File(filename).name.ifEmpty { file.name }
            val createdUri = DocumentsContract.createDocument(
                contentResolver,
                parentDocUri,
                mimeType,
                safeName
            ) ?: return false
            contentResolver.openOutputStream(createdUri)?.use { out ->
                file.inputStream().use { input -> input.copyTo(out) }
            } ?: return false
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isPathInsideAppSandbox(file: File): Boolean {
        val canonical = file.canonicalPath
        val filesRoot = filesDir.canonicalPath + File.separator
        val cacheRoot = cacheDir.canonicalPath + File.separator
        return canonical.startsWith(filesRoot) || canonical.startsWith(cacheRoot)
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
        val isVideo = mimeType.lowercase().startsWith("video/")
        var insertedUri: android.net.Uri? = null
        return try {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(
                        MediaStore.MediaColumns.RELATIVE_PATH,
                        if (isVideo) "Movies/Orbixa" else "Pictures/Orbixa"
                    )
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
            }
            val collection = if (isVideo) {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            val uri = contentResolver.insert(collection, values) ?: return false
            insertedUri = uri
            val outStream = contentResolver.openOutputStream(uri)
            if (outStream == null) {
                contentResolver.delete(uri, null, null)
                return false
            }
            outStream.use { out ->
                file.inputStream().use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val clearPending = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                contentResolver.update(uri, clearPending, null, null)
            }
            true
        } catch (_: Exception) {
            insertedUri?.let { uri ->
                try {
                    contentResolver.delete(uri, null, null)
                } catch (_: Exception) {}
            }
            false
        }
    }
}
