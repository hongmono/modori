package app.modori

import android.app.Activity
import android.content.ClipData
import android.net.Uri
import android.view.DragEvent
import android.view.View
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import java.nio.ByteBuffer

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class ChatDropsTest {
    @Test fun aDropIsBoundToTheSameWritableComposerFromStartToFinish() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val view = View(activity)
        activity.setContentView(view)
        val codec = StandardMethodCodec.INSTANCE
        val messages = mutableListOf<String>()
        lateinit var handler: BinaryMessenger.BinaryMessageHandler
        val messenger = object : BinaryMessenger {
            override fun setMessageHandler(channel: String, callback: BinaryMessenger.BinaryMessageHandler?) {
                handler = callback!!
            }
            override fun send(channel: String, data: ByteBuffer?) = send(channel, data, null)
            override fun send(channel: String, data: ByteBuffer?, reply: BinaryMessenger.BinaryReply?) {
                messages.add(codec.decodeMethodCall(data!!.apply { flip() }).method)
                reply?.reply(codec.encodeSuccessEnvelope(null).apply { flip() })
            }
        }
        fun target(id: Int) = handler.onMessage(codec.encodeMethodCall(MethodCall("target", id)).apply { flip() }) {}
        view.setOnDragListener(ChatDrops(activity, messenger) { messages.add("ended") })
        val photo = ClipData("capture", arrayOf("image/png"), ClipData.Item(Uri.parse("content://screenshots/1")))
        val doc = ClipData("doc", arrayOf("application/pdf"), ClipData.Item(Uri.parse("content://documents/2")))
        fun drag(action: Int, clip: ClipData): Boolean {
            val event = ReflectionHelpers.callStaticMethod<DragEvent>(DragEvent::class.java, "obtain")
            ReflectionHelpers.setField(event, "mAction", action)
            ReflectionHelpers.setField(event, "mClipDescription", clip.description)
            if (action == DragEvent.ACTION_DROP) ReflectionHelpers.setField(event, "mClipData", clip)
            return view.dispatchDragEvent(event)
        }
        assertFalse(drag(DragEvent.ACTION_DRAG_STARTED, photo))
        target(1)
        assertTrue(drag(DragEvent.ACTION_DRAG_STARTED, photo))
        target(2)
        assertFalse(drag(DragEvent.ACTION_DROP, photo))
        drag(DragEvent.ACTION_DRAG_ENDED, photo)
        for (clip in listOf(photo, doc)) {
            assertTrue(drag(DragEvent.ACTION_DRAG_STARTED, clip))
            assertTrue(drag(DragEvent.ACTION_DROP, clip))
            drag(DragEvent.ACTION_DRAG_ENDED, clip)
        }
        assertEquals(listOf("start", "ended", "start", "drop", "ended", "start", "drop", "ended"), messages)
    }
}
