package com.cuzzytech.paintshop

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingSave: MethodChannel.Result? = null
    private var pendingPath: String? = null
    private val backupRequest = 7413

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paintshop_lite/backup")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                } else if (pendingSave != null) {
                    result.error("BUSY", "Backup save is in progress", null)
                } else {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    if (path == null || name == null || !File(path).isFile) {
                        result.error("INVALID_FILE", "Backup file missing", null)
                    } else {
                        pendingSave = result
                        pendingPath = path
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/octet-stream"
                                putExtra(Intent.EXTRA_TITLE, name)
                            }
                            startActivityForResult(intent, backupRequest)
                        } catch (e: Exception) {
                            pendingSave = null
                            pendingPath = null
                            result.error("SAVE_FAILED", "Unable to open file picker", null)
                        }
                    }
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != backupRequest) return
        val result = pendingSave ?: return
        val path = pendingPath
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || path == null) {
            pendingSave = null
            pendingPath = null
            result.success(false)
            return
        }
        Thread {
            val saved = try {
                val output = contentResolver.openOutputStream(uri, "w")
                    ?: throw IllegalStateException("Destination unavailable")
                output.use { stream -> File(path).inputStream().use { it.copyTo(stream) } }
                true
            } catch (e: Exception) { false }
            runOnUiThread {
                pendingSave = null
                pendingPath = null
                if (saved) result.success(true)
                else result.error("SAVE_FAILED", "Unable to write backup", null)
            }
        }.start()
    }
}
