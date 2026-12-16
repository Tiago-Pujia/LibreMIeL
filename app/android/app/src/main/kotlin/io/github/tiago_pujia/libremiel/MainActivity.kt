package io.github.tiago_pujia.libremiel

import android.annotation.SuppressLint
import android.app.DownloadManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import androidx.annotation.NonNull
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val updaterChannel = "io.github.tiago_pujia.libremiel/updater"
    private val androidSystemChannel = "io.github.tiago_pujia.libremiel/android_system"
    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "getSupportedAbis" -> {
                    val abis = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        Build.SUPPORTED_ABIS.toList()
                    } else {
                        @Suppress("DEPRECATION")
                        listOf(Build.CPU_ABI, Build.CPU_ABI2).filter { it.isNotEmpty() }
                    }
                    result.success(abis)
                }
                "canRequestPackageInstalls" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(packageManager.canRequestPackageInstalls())
                    } else {
                        result.success(true)
                    }
                }
                "openInstallPermissionSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                            data = Uri.parse("package:$packageName")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                "installApk" -> {
                    val apkPath = call.argument<String>("apkPath")
                    if (apkPath.isNullOrEmpty()) {
                        result.error("INVALID_PATH", "Ruta de APK no provista o vacía", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val apkFile = File(apkPath)
                        if (!apkFile.exists()) {
                            result.error("FILE_NOT_FOUND", "El archivo APK no existe en $apkPath", null)
                            return@setMethodCallHandler
                        }
                        val contentUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            apkFile
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(contentUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", e.localizedMessage, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, androidSystemChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "isIgnoringBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        result.success(pm?.isIgnoringBatteryOptimizations(packageName) ?: false)
                    } else {
                        result.success(true)
                    }
                }
                "requestIgnoreBatteryOptimizations" -> {
                    result.success(openBatteryOptimizationSettings())
                }
                "openAppNotificationSettings" -> {
                    result.success(openNotificationSettings())
                }
                "openLocalFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    if (filePath.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        result.success(openLocalFileWithProvider(filePath, mimeType))
                    }
                }
                "fileExists" -> {
                    val filePath = call.argument<String>("filePath")
                    result.success(checkLocalFileExists(filePath))
                }
                "saveToPublicDownloads" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val fileName = call.argument<String>("fileName")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    val subFolder = call.argument<String>("subFolder") ?: "LibreMIeL"
                    if (sourcePath.isNullOrEmpty() || fileName.isNullOrEmpty()) {
                        result.success(null)
                    } else {
                        ioExecutor.execute {
                            val saved = saveFileToPublicDownloads(
                                sourcePath = sourcePath,
                                fileName = fileName,
                                mimeType = mimeType,
                                subFolder = subFolder
                            )
                            runOnUiThread {
                                result.success(saved)
                            }
                        }
                    }
                }
                "openDownloadsFolder" -> {
                    val subFolder = call.argument<String>("subFolder") ?: "LibreMIeL"
                    result.success(openDownloadsFolderIntent(subFolder))
                }
                else -> result.notImplemented()
            }
        }
    }

    @SuppressLint("BatteryLife")
    private fun openBatteryOptimizationSettings(): Boolean {
        val candidates = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            candidates.add(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
            )
            candidates.add(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
        }
        candidates.add(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
        )
        return launchFirstResolvableIntent(candidates)
    }

    private fun openNotificationSettings(): Boolean {
        val candidates = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            candidates.add(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                }
            )
        }
        candidates.add(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
        )
        return launchFirstResolvableIntent(candidates)
    }

    private fun checkLocalFileExists(filePath: String?): Boolean {
        if (filePath.isNullOrEmpty()) return false
        return try {
            if (filePath.startsWith("content://")) {
                contentResolver.openAssetFileDescriptor(Uri.parse(filePath), "r")?.use { true } ?: false
            } else {
                File(filePath).exists()
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun saveFileToPublicDownloads(
        sourcePath: String,
        fileName: String,
        mimeType: String,
        subFolder: String
    ): Map<String, Any>? {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists() || !sourceFile.isFile) return null

        val sanitizedSubFolder = subFolder.trim().trim('/')
        val displayFolder = if (sanitizedSubFolder.isNotEmpty()) {
            "Descargas/$sanitizedSubFolder"
        } else {
            "Descargas"
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return try {
                val relativePath = if (sanitizedSubFolder.isNotEmpty()) {
                    "${Environment.DIRECTORY_DOWNLOADS}/$sanitizedSubFolder"
                } else {
                    Environment.DIRECTORY_DOWNLOADS
                }
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(MediaStore.Downloads.MIME_TYPE, mimeType)
                    put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }

                val resolver = applicationContext.contentResolver
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return null

                try {
                    resolver.openOutputStream(uri)?.use { output ->
                        sourceFile.inputStream().use { input ->
                            input.copyTo(output)
                        }
                        output.flush()
                    } ?: throw IOException("No se pudo abrir el flujo de escritura en MediaStore.")

                    val completeValues = ContentValues().apply {
                        put(MediaStore.Downloads.IS_PENDING, 0)
                    }
                    resolver.update(uri, completeValues, null, null)
                } catch (e: Exception) {
                    try {
                        resolver.delete(uri, null, null)
                    } catch (_: Exception) {}
                    throw e
                }

                var savedName = fileName
                try {
                    resolver.query(
                        uri,
                        arrayOf(MediaStore.Downloads.DISPLAY_NAME),
                        null,
                        null,
                        null
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val idx = cursor.getColumnIndex(MediaStore.Downloads.DISPLAY_NAME)
                            if (idx >= 0) {
                                val queried = cursor.getString(idx)
                                if (!queried.isNullOrBlank()) {
                                    savedName = queried
                                }
                            }
                        }
                    }
                } catch (_: Exception) {}

                try {
                    sourceFile.delete()
                } catch (_: Exception) {}

                mapOf(
                    "filePath" to uri.toString(),
                    "fileName" to savedName,
                    "displayFolder" to displayFolder,
                    "isPublicDownload" to true
                )
            } catch (_: Exception) {
                null
            }
        }

        // Android 7–9 (API 24–28): escritura directa en Download público + MediaScanner.
        return try {
            @Suppress("DEPRECATION")
            val publicDownloads = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS
            )
            val targetDir = if (sanitizedSubFolder.isNotEmpty()) {
                File(publicDownloads, sanitizedSubFolder)
            } else {
                publicDownloads
            }
            if (!targetDir.exists() && !targetDir.mkdirs()) {
                return null
            }
            val destFile = allocateUniqueFile(targetDir, fileName)
            sourceFile.inputStream().use { input ->
                destFile.outputStream().use { output ->
                    input.copyTo(output)
                    output.flush()
                }
            }
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(destFile.absolutePath),
                arrayOf(mimeType),
                null
            )
            try {
                sourceFile.delete()
            } catch (_: Exception) {}

            mapOf(
                "filePath" to destFile.absolutePath,
                "fileName" to destFile.name,
                "displayFolder" to displayFolder,
                "isPublicDownload" to true
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun allocateUniqueFile(dir: File, desiredName: String): File {
        var candidate = File(dir, desiredName)
        if (!candidate.exists()) return candidate

        val dotIdx = desiredName.lastIndexOf('.')
        val stem = if (dotIdx > 0) desiredName.substring(0, dotIdx) else desiredName
        val ext = if (dotIdx > 0) desiredName.substring(dotIdx) else ""
        var index = 1
        while (candidate.exists()) {
            candidate = File(dir, "$stem ($index)$ext")
            index++
        }
        return candidate
    }

    private fun openDownloadsFolderIntent(subFolder: String): Boolean {
        val sanitizedSubFolder = subFolder.trim().trim('/')
        val candidates = mutableListOf<Intent>()

        // 1. Intent oficial del sistema para abrir Descargas (Samsung Mis Archivos, Pixel Files, Xiaomi, etc.).
        candidates.add(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS))

        // 2. Fallback directo a carpeta Download/LibreMIeL o Download vía DocumentsUI.
        if (sanitizedSubFolder.isNotEmpty()) {
            val encodedSub = Uri.encode(sanitizedSubFolder)
            candidates.add(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(
                        Uri.parse(
                            "content://com.android.externalstorage.documents/document/primary%3ADownload%2F$encodedSub"
                        ),
                        DocumentsContract.Document.MIME_TYPE_DIR
                    )
                }
            )
        }
        candidates.add(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(
                    Uri.parse("content://com.android.externalstorage.documents/document/primary%3ADownload"),
                    DocumentsContract.Document.MIME_TYPE_DIR
                )
            }
        )
        candidates.add(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(
                    Uri.parse("content://com.android.externalstorage.documents/root/primary"),
                    DocumentsContract.Document.MIME_TYPE_DIR
                )
            }
        )

        if (launchFirstResolvableIntent(candidates)) {
            return true
        }

        // 3. Último recurso: abrir gestor de archivos conocido del sistema.
        val knownManagers = listOf(
            "com.sec.android.app.myfiles",
            "com.google.android.apps.nbu.files",
            "com.google.android.documentsui",
            "com.android.documentsui"
        )
        for (pkg in knownManagers) {
            try {
                val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                if (launchIntent != null) {
                    launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(launchIntent)
                    return true
                }
            } catch (_: Exception) {}
        }
        return false
    }

    private fun openLocalFileWithProvider(filePath: String, mimeType: String): Boolean {
        return try {
            val contentUri: Uri
            var resolvedMime = mimeType
            if (filePath.startsWith("content://")) {
                contentUri = Uri.parse(filePath)
                if (!checkLocalFileExists(filePath)) return false
                if (resolvedMime.isBlank() || resolvedMime == "application/octet-stream") {
                    val detected = contentResolver.getType(contentUri)
                    if (!detected.isNullOrBlank()) {
                        resolvedMime = detected
                    }
                }
            } else {
                val file = File(filePath)
                if (!file.exists()) return false
                contentUri = FileProvider.getUriForFile(
                    this,
                    "$packageName.fileprovider",
                    file
                )
            }
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, resolvedMime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchFirstResolvableIntent(intents: List<Intent>): Boolean {
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {
                // Probar siguiente fallback si el OEM bloquea este Intent.
            }
        }
        return false
    }
}
