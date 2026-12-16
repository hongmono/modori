package app.modori

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

internal data class SharedDraft(val text: String, val files: List<Uri>) {
    companion object {
        @Suppress("DEPRECATION")
        fun read(intent: Intent): SharedDraft {
            val text = linkedSetOf<String>()
            val files = linkedSetOf<Uri>()
            fun add(value: Any?) {
                when (value) {
                    is CharSequence -> if (value.isNotBlank()) text.add(value.toString())
                    is Uri -> when (value.scheme) {
                        "content" -> files.add(value)
                        "https", "http" -> text.add(value.toString())
                        else -> error("Unsupported share")
                    }
                    is List<*> -> value.forEach { add(it) }
                    is Array<*> -> value.forEach { add(it) }
                }
            }
            add(intent.extras?.get(Intent.EXTRA_TEXT))
            add(intent.extras?.get(Intent.EXTRA_STREAM))
            intent.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) {
                    val item = clip.getItemAt(i)
                    add(item.text)
                    add(item.uri)
                }
            }
            require(text.isNotEmpty() || files.isNotEmpty())
            return SharedDraft(text.joinToString("\n"), files.toList())
        }
    }
}

// Store intents until Dart is listening, including the one that launched the app.
// The Dart client drains one at a time so file copies cannot reorder shares.
internal class IncomingShares(private val context: Context, messenger: BinaryMessenger) {
    private val pending = ArrayDeque<Intent>()
    private val channel = MethodChannel(messenger, "modori/shares")
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "take") return@setMethodCallHandler result.notImplemented()
            val intent = pending.removeFirstOrNull() ?: return@setMethodCallHandler result.success(null)
            thread(name = "modori-share") {
                try {
                    val draft = SharedDraft.read(intent)
                    val files = if (draft.files.isEmpty()) emptyList() else
                        DraftImports.copyFiles(context, draft.files, null, null, call.argument<Int>("remaining") ?: 10)
                    main.post { result.success(mapOf("text" to draft.text, "files" to files)) }
                } catch (_: Exception) {
                    main.post { result.error("share", "공유한 파일을 열 수 없어요. 파일 개수와 크기를 확인해 주세요.", null) }
                }
            }
        }
    }

    fun offer(intent: Intent, restored: Boolean = false): Boolean {
        if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) return false
        if (!restored && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
            pending.addLast(Intent(intent))
            channel.invokeMethod("available", null)
        }
        intent.removeExtra("room")
        intent.action = Intent.ACTION_MAIN
        intent.clipData = null
        intent.removeExtra(Intent.EXTRA_TEXT)
        intent.removeExtra(Intent.EXTRA_STREAM)
        return true
    }
}
