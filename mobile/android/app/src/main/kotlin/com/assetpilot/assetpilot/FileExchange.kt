package com.assetpilot.assetpilot

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResult
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream
import java.io.OutputStream
import kotlin.concurrent.thread

/**
 * 用系統的「檔案」畫面挑檔案和存檔案，不需要儲存空間的權限。
 *
 * 備份檔可能有幾 GB，一律邊讀邊寫。Dart 端在 `lib/platform/file_exchange.dart`。
 * 要在 Activity 建立時就建立，系統才認得之後送回來的結果。
 */
class FileExchange(private val activity: ComponentActivity) : MethodChannel.MethodCallHandler {
    /** 等著使用者選好的那一次。[file] 是 App 暫存資料夾裡的檔案。 */
    private class Waiting(val file: File, val answer: MethodChannel.Result)

    private var waiting: Waiting? = null
    private val pick = activity.registerForActivityResult(StartActivityForResult(), ::picked)
    private val save = activity.registerForActivityResult(StartActivityForResult(), ::placed)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // 很多檔案的種類寫得不對（例如 CSV 變成 Excel），限制種類會選不到，所以全部都能選。
            "pick" -> ask(call.argument<String>("to"), result) {
                pick.launch(document(Intent.ACTION_OPEN_DOCUMENT, "*/*"))
            }
            "save" -> ask(call.argument<String>("from"), result) {
                val mime = call.argument<String>("mime").orEmpty().ifEmpty { "application/octet-stream" }
                save.launch(document(Intent.ACTION_CREATE_DOCUMENT, mime).putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")))
            }
            else -> result.notImplemented()
        }
    }

    private fun document(action: String, mime: String) = Intent(action).addCategory(Intent.CATEGORY_OPENABLE).setType(mime)

    private fun ask(path: String?, result: MethodChannel.Result, open: () -> Unit) {
        if (path.isNullOrEmpty()) return result.error("failed", "沒有檔案位置", null)
        if (waiting != null) return result.error("busy", "上一個還沒選完", null)
        waiting = Waiting(File(path), result)
        try {
            open()
        } catch (e: ActivityNotFoundException) {
            waiting = null
            result.error("no_screen", e.message, null)
        }
    }

    private fun chosen(result: ActivityResult): Uri? = result.data?.data.takeIf { result.resultCode == Activity.RESULT_OK }

    private fun picked(result: ActivityResult) {
        val now = waiting ?: return
        val uri = chosen(result) ?: return answer(now) { it.success(null) }
        thread {
            try {
                val name = displayName(uri)
                fill(now.file) { activity.contentResolver.openInputStream(uri) }
                answer(now) { it.success(name) }
            } catch (e: Exception) {
                answer(now) { it.error("failed", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun placed(result: ActivityResult) {
        val uri = chosen(result)
        val now = waiting
        if (now == null) {
            // 系統在選位置時收掉了 App，已經沒有東西可以存。留下空的檔案會讓人以為備份好了。
            if (uri != null) thread { if (isEmpty(uri)) delete(uri) }
            return
        }
        if (uri == null) return answer(now) { it.success(false) }
        thread {
            try {
                // t 是先清空：選了原本就有的檔案時，尾巴不能留下舊的內容。
                place(now.file, { activity.contentResolver.openOutputStream(uri, "wt") }, { isEmpty(uri) }, { delete(uri) })
                answer(now) { it.success(true) }
            } catch (e: Exception) {
                answer(now) { it.error("failed", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun answer(now: Waiting, reply: (MethodChannel.Result) -> Unit) = activity.runOnUiThread {
        waiting = null
        reply(now.answer)
    }

    private fun displayName(uri: Uri): String = text(uri, OpenableColumns.DISPLAY_NAME) ?: uri.lastPathSegment.orEmpty()

    private fun isEmpty(uri: Uri): Boolean = text(uri, OpenableColumns.SIZE) == "0"

    private fun text(uri: Uri, column: String): String? = try {
        activity.contentResolver.query(uri, arrayOf(column), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
    } catch (_: Exception) {
        null // 有些雲端硬碟不回答，內容還是讀得到
    }

    private fun delete(uri: Uri) {
        try {
            DocumentsContract.deleteDocument(activity.contentResolver, uri)
        } catch (_: Exception) {
            // 有些位置不能刪，已經告訴使用者沒有存好
        }
    }

    companion object {
        /** 把 [open] 的內容寫進 [file]。失敗時不留下半個檔案。 */
        internal fun fill(file: File, open: () -> InputStream?) {
            try {
                (open() ?: throw FileNotFoundException()).use { from -> file.outputStream().use { from.copyTo(it, BUFFER) } }
            } catch (e: Exception) {
                file.delete()
                throw e
            }
        }

        /**
         * 把 [file] 存到使用者選的位置，存不成時用 [drop] 拿掉不完整的檔案。
         *
         * 選了原本就有的檔案、卻連打開都失敗（例如雲端硬碟離線）時，舊的內容還完整，不能刪掉。
         */
        internal fun place(file: File, open: () -> OutputStream?, isEmpty: () -> Boolean, drop: () -> Unit) {
            var opened = false
            try {
                send(file) { open().also { opened = it != null } }
            } catch (e: Exception) {
                if (opened || isEmpty()) drop()
                throw e
            }
        }

        /** 把 [file] 全部寫到 [open]。關閉時才發現寫不進去也算失敗。 */
        internal fun send(file: File, open: () -> OutputStream?) {
            file.inputStream().use { from -> (open() ?: throw FileNotFoundException()).use { from.copyTo(it, BUFFER) } }
        }

        private const val BUFFER = 256 * 1024
    }
}
