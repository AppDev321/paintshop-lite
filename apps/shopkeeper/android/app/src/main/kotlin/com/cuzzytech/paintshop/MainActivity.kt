package com.cuzzytech.paintshop

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.os.ParcelFileDescriptor
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var thermalPrinter: ThermalPrinterChannel? = null
    private var pendingSave: MethodChannel.Result? = null
    private var pendingPath: String? = null
    private var pendingFolder: MethodChannel.Result? = null
    private val backupRequest = 7413
    private val folderRequest = 7414
    private val targetName = "PaintShop_Backup.psbackup"
    private val stageName = "PaintShop_Backup.pending"
    private val previousName = "PaintShop_Backup.previous.psbackup"
    private class ProtectedBackup : Exception()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        thermalPrinter?.dispose()
        thermalPrinter = ThermalPrinterChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paintshop_lite/backup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "chooseFolder" -> {
                        if (pendingFolder != null || pendingSave != null) {
                            result.error("BUSY", "Backup picker is in progress", null)
                        } else {
                            pendingFolder = result
                            try {
                                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                                    putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                                }
                                startActivityForResult(intent, folderRequest)
                            } catch (e: Exception) {
                                pendingFolder = null
                                result.error("FOLDER_FAILED", "Unable to select folder", null)
                            }
                        }
                    }
                    "replaceDaily" -> {
                        val folder = call.argument<String>("folder")
                        val path = call.argument<String>("path")
                        val digest = call.argument<String>("digest")
                        val known = call.argument<List<String>>("known")?.toSet() ?: emptySet()
                        if (folder == null || path == null || digest == null) {
                            result.error("INVALID_FILE", "Backup parameters missing", null)
                        } else {
                            Thread {
                                try {
                                    replaceDaily(Uri.parse(folder), File(path), digest, known)
                                    runOnUiThread { result.success(null) }
                                } catch (e: ProtectedBackup) {
                                    runOnUiThread { result.error("BACKUP_PROTECTED", "Existing backup protected", null) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("SAVE_FAILED", "Unable to update backup", null) }
                                }
                            }.start()
                        }
                    }
                    "save" -> {
                        if (pendingSave != null || pendingFolder != null) {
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
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        thermalPrinter?.onRequestPermissionsResult(requestCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        thermalPrinter?.dispose()
        thermalPrinter = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == folderRequest) {
            val result = pendingFolder ?: return
            pendingFolder = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                result.success(null)
                return
            }
            try {
                require(uri.authority == "com.android.externalstorage.documents")
                val flags = (data?.flags ?: 0) and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                require(flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION != 0)
                contentResolver.takePersistableUriPermission(uri, flags)
                val id = DocumentsContract.getTreeDocumentId(uri)
                val label = if (id.startsWith("primary:")) "Internal storage/" + id.substringAfter(':') else id.replace(':', '/')
                result.success(mapOf("folder" to uri.toString(), "label" to label))
            } catch (e: Exception) {
                result.error("FOLDER_FAILED", "Select a local storage folder", null)
            }
            return
        }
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

    private fun child(tree: Uri, name: String): Uri? {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
        val cursor = contentResolver.query(children, projection, null, null, null)
            ?: throw IllegalStateException("Folder unavailable")
        cursor.use {
            var found: Uri? = null
            while (it.moveToNext()) {
                if (it.getString(1) == name) {
                    if (found != null || it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) throw ProtectedBackup()
                    found = DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
                }
            }
            return found
        }
    }

    private fun hash(uri: Uri): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val stream = contentResolver.openInputStream(uri) ?: throw IllegalStateException("Backup unavailable")
        stream.use {
            val buffer = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                val n = it.read(buffer)
                if (n < 0) break
                total += n
                require(total <= 64L * 1024 * 1024)
                digest.update(buffer, 0, n)
            }
        }
        return Base64.encodeToString(digest.digest(), Base64.NO_WRAP)
    }

    private fun rename(uri: Uri, name: String): Uri =
        DocumentsContract.renameDocument(contentResolver, uri, name)
            ?: throw IllegalStateException("Backup rename failed")

    private fun remove(uri: Uri) {
        check(DocumentsContract.deleteDocument(contentResolver, uri))
    }

    private fun replaceDaily(tree: Uri, source: File, digest: String, known: Set<String>) {
        require(tree.authority == "com.android.externalstorage.documents" && source.isFile)
        require(contentResolver.persistedUriPermissions.any { it.uri == tree && it.isReadPermission && it.isWritePermission })
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        fun trusted(uri: Uri) = known.contains(hash(uri))
        val old = child(tree, previousName)
        if (old != null) {
            if (!trusted(old)) throw ProtectedBackup()
            val current = child(tree, targetName)
            if (current == null) rename(old, targetName)
            else {
                if (!trusted(current)) throw ProtectedBackup()
                remove(old)
            }
        }
        val current = child(tree, targetName)
        if (current != null && !trusted(current)) throw ProtectedBackup()
        val leftover = child(tree, stageName)
        if (leftover != null) {
            if (current != null) remove(leftover)
            else if (trusted(leftover)) rename(leftover, targetName)
            else throw ProtectedBackup()
        }
        var stage: Uri? = null
        try {
            val created = DocumentsContract.createDocument(contentResolver, parent, "application/octet-stream", stageName)
                ?: throw IllegalStateException("Unable to create backup")
            stage = created
            check(child(tree, stageName) != null)
            val descriptor = contentResolver.openFileDescriptor(created, "w")
                ?: throw IllegalStateException("Backup destination unavailable")
            ParcelFileDescriptor.AutoCloseOutputStream(descriptor).use { output ->
                source.inputStream().use { it.copyTo(output) }
                output.flush()
                output.fd.sync()
            }
            check(hash(created) == digest)
            val target = child(tree, targetName)
            if (target != null) {
                if (!trusted(target)) throw ProtectedBackup()
                rename(target, previousName)
            }
            val promoted = rename(created, targetName)
            stage = null
            check(child(tree, targetName) != null && hash(promoted) == digest)
            child(tree, previousName)?.let { remove(it) }
        } catch (e: Exception) {
            try {
                if (child(tree, targetName) == null) {
                    child(tree, previousName)?.let { rename(it, targetName) }
                }
            } catch (_: Exception) {}
            try { stage?.let { remove(it) } } catch (_: Exception) {}
            throw e
        }
    }
}
