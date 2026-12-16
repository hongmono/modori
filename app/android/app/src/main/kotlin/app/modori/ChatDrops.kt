package app.modori

import android.app.Activity
import android.content.ClipDescription
import android.os.Build
import android.view.DragEvent
import android.view.View
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

// A grant belongs to one drop. Ask the visible composer to claim it before
// copying, so a different room can never inherit a delayed file import.
internal class ChatDrops(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val ended: () -> Unit,
) : View.OnDragListener {
    private val channel = MethodChannel(messenger, "modori/drop")
    private var target: Int? = null
    private var started: Int? = null
    private var pending: ((Int, MethodChannel.Result) -> Unit)? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "target" -> {
                    target = call.arguments as? Int
                    result.success(null)
                }
                "take" -> {
                    val take = pending
                    pending = null
                    if (take == null) result.error("expired", null, null)
                    else take(call.argument<Int>("remaining") ?: 0, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDrag(view: View, event: DragEvent): Boolean {
        if (Build.VERSION.SDK_INT < 24) return false
        when (event.action) {
            DragEvent.ACTION_DRAG_STARTED -> {
                val id = target ?: return false
                if (pending != null || !accepts(event.clipDescription)) return false
                started = id
                channel.invokeMethod("start", id)
                return true
            }
            DragEvent.ACTION_DRAG_ENDED -> {
                started = null
                ended()
            }
            DragEvent.ACTION_DROP -> {
                val id = started ?: return false
                if (id != target || pending != null) return false
                val files = DraftImports.files(event.clipData)
                if (files.isEmpty()) return false
                val grant = runCatching { activity.requestDragAndDropPermissions(event) }.getOrNull()
                val context = activity.applicationContext
                val copy = { remaining: Int, result: MethodChannel.Result ->
                    thread(name = "modori-drop") {
                        try {
                            val rows = DraftImports.copyFiles(context, files, null, null, remaining)
                            result.success(rows)
                        } catch (_: Exception) {
                            result.error(if (files.size > remaining) "count" else "import", null, null)
                        } finally {
                            grant?.release()
                        }
                    }
                    Unit
                }
                pending = copy
                channel.invokeMethod("drop", id, object : MethodChannel.Result {
                    private fun finish() {
                        if (pending === copy) {
                            pending = null
                            grant?.release()
                        }
                    }
                    override fun success(result: Any?) = finish()
                    override fun error(code: String, message: String?, details: Any?) = finish()
                    override fun notImplemented() = finish()
                })
            }
        }
        return true
    }

    companion object {
        fun accepts(description: ClipDescription?): Boolean {
            if (description == null) return false
            return (0 until description.mimeTypeCount).any {
                val type = description.getMimeType(it)
                type != ClipDescription.MIMETYPE_TEXT_INTENT && !type.startsWith("application/vnd.android.activity") &&
                    !type.startsWith("application/vnd.android.task") && !type.startsWith("application/vnd.android.shortcut")
            }
        }
    }
}
