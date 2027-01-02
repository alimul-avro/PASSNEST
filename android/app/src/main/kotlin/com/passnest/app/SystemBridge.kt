package com.passnest.app

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.PersistableBundle
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// A provider of its own, so that it can't clash with one of a plugin.
class PhotoProvider : FileProvider()

/// The parts of Android that Flutter has no functions for. The Dart side is in
/// lib/core/platform/system_bridge.dart.
class SystemBridge(private val activity: Activity, engine: FlutterEngine) {
    companion object {
        private const val PHOTO = 4711
    }

    private var photoResult: MethodChannel.Result? = null
    private val photo = File(File(activity.cacheDir, "photos"), "code.jpg")

    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.passnest.app/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "copySecret" -> result.success(copy(call.arguments as String))
                    "takePhoto" -> takePhoto(result)
                    else -> result.notImplemented()
                }
            }
    }

    /// Android 13 and newer hide the preview of a sensitive clip.
    private fun copy(text: String): Boolean {
        val clip = ClipData.newPlainText("PASSNEST", text)
        val extras = PersistableBundle()
        extras.putBoolean("android.content.extra.IS_SENSITIVE", true)
        if (android.os.Build.VERSION.SDK_INT >= 24) clip.description.extras = extras
        val manager = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        manager.setPrimaryClip(clip)
        return manager.primaryClipDescription?.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) != false
    }

    /// Uses the camera app, so PASSNEST needs no camera permission.
    private fun takePhoto(result: MethodChannel.Result) {
        photoResult?.success(null)
        photoResult = null
        try {
            photo.parentFile?.mkdirs()
            photo.delete()
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.photos", photo)
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            photoResult = result
            activity.startActivityForResult(intent, PHOTO)
        } catch (e: Exception) {
            photoResult = null
            result.error("camera", "No camera app", null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != PHOTO) return false
        val result = photoResult
        photoResult = null
        val bytes = if (resultCode == Activity.RESULT_OK && photo.exists()) photo.readBytes() else null
        photo.delete()
        result?.success(bytes)
        return true
    }
}
