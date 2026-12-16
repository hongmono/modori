package app.modori

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.speech.RecognizerIntent
import android.view.InputDevice
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import kotlin.concurrent.thread

// Read only on an explicit paste. Copy content URIs while the clipboard or IME
// grant is still valid. No path received from a clipboard becomes a local path.
internal object DraftImports {
    const val MAX_BYTES = 110L * 1024 * 1024

    fun files(clip: ClipData?): List<Uri> = if (clip == null) emptyList() else
        (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri?.takeIf { uri -> uri.scheme == "content" } }

    fun copy(input: InputStream, output: OutputStream, limit: Long): Long {
        val buffer = ByteArray(64 * 1024)
        var length = 0L
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            length += n
            require(length <= limit)
            output.write(buffer, 0, n)
        }
        return length
    }

    fun copyFiles(c: Context, uris: List<Uri>, bytes: ByteArray?, mime: String?, remaining: Int): List<Map<String, String>> {
        require(uris.size in 1..remaining && remaining <= 10)
        val resolver = c.contentResolver
        val folder = File(c.cacheDir, "composer/${UUID.randomUUID()}")
        check(folder.mkdirs())
        var left = MAX_BYTES
        try {
            return uris.mapIndexed { index, uri ->
                val readable = uri.scheme == "content" && uri.authority != "${c.packageName}.updates"
                require(readable || bytes != null)
                val label = if (!readable) null else runCatching {
                    resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                        if (it.moveToFirst()) it.getString(0) else null
                    }
                }.getOrNull()
                val type = mime ?: resolver.getType(uri)
                val extension = MimeTypeMap.getSingleton().getExtensionFromMimeType(type)
                val base = label?.substringAfterLast('/')?.substringAfterLast('\\')
                    ?.filterNot { it.isISOControl() }?.trim()?.takeIf { it.isNotBlank() && it != "." && it != ".." }
                    ?: "붙여넣기-${index + 1}"
                val name = if (extension != null && base.substringAfterLast('.', "").isEmpty()) "$base.$extension" else base
                val file = File(folder, "$index.${extension ?: "bin"}")
                val stream = bytes?.inputStream() ?: resolver.openInputStream(uri) ?: error("no stream")
                stream.use { input -> file.outputStream().use { left -= copy(input, it, left) } }
                mapOf("path" to file.absolutePath, "name" to name)
            }
        } catch (failure: Exception) {
            folder.deleteRecursively()
            throw failure
        }
    }
}

internal val InputDevice.isPhysicalKeyboard: Boolean
    get() = !isVirtual && keyboardType == InputDevice.KEYBOARD_TYPE_ALPHABETIC

internal class ComposerBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private var voice: MethodChannel.Result? = null
    private val voiceCode = 17863
    var editorId: Int? = null
        private set

    init {
        MethodChannel(messenger, "modori/composer").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "editorFocus" -> {
                        val id = call.arguments as Int
                        if (id > 0) editorId = id else if (editorId == -id) editorId = null
                        result.success(null)
                    }
                    "restartInput" -> {
                        // Rebind to Flutter's cleared buffer without dropping editor focus.
                        activity.currentFocus?.let {
                            activity.getSystemService(android.view.inputmethod.InputMethodManager::class.java).restartInput(it)
                        }
                        result.success(null)
                    }
                    "hasPhysicalKeyboard" -> result.success(InputDevice.getDeviceIds().any {
                        InputDevice.getDevice(it)?.isPhysicalKeyboard == true
                    })
                    "videoThumbnail" -> VideoThumbnail.request(call.argument<String>("url").orEmpty()) { result.success(it) }
                    "paste", "insert" -> {
                        val keyboard = call.method == "insert"
                        val uris = if (keyboard) listOf(Uri.parse(call.argument<String>("uri").orEmpty()))
                            else DraftImports.files(activity.getSystemService(ClipboardManager::class.java).primaryClip)
                        if (uris.isEmpty()) {
                            result.success(emptyList<String>())
                            return@setMethodCallHandler
                        }
                        val bytes = call.argument<ByteArray>("bytes")?.takeIf { it.isNotEmpty() }
                        val mime = call.argument<String>("mime")
                        val remaining = call.argument<Int>("remaining") ?: 0
                        if (uris.size > remaining) {
                            result.error("count", null, null)
                            return@setMethodCallHandler
                        }
                        thread {
                            try {
                                val copied = DraftImports.copyFiles(activity.applicationContext, uris, bytes, mime, remaining)
                                result.success(copied)
                            } catch (_: Exception) { result.error("import", null, null) }
                        }
                    }
                    "open" -> {
                        val file = File(call.argument<String>("path")!!).canonicalFile
                        require(file.isFile && listOf("composer", "file_picker", "image-shares").any {
                            file.path.startsWith(File(activity.cacheDir, it).canonicalPath + File.separator)
                        })
                        val name = call.argument<String>("name") ?: file.name
                        val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.').lowercase())
                        val fallback = call.argument<String>("type")?.takeIf { it != "application/octet-stream" }
                        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file, name)
                        activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, type ?: fallback ?: "*/*")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        result.success(null)
                    }
                    "dictate" -> {
                        if (voice != null) return@setMethodCallHandler result.error("busy", null, null)
                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ko-KR")
                        activity.startActivityForResult(intent, voiceCode)
                        voice = result
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) { result.error("unavailable", null, null) }
        }
    }

    fun onResult(code: Int, result: Int, data: Intent?): Boolean {
        if (code != voiceCode) return false
        val text = if (result == Activity.RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
        voice?.success(text)
        voice = null
        return true
    }
}
