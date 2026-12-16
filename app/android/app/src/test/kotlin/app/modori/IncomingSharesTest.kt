package app.modori

import android.content.ClipData
import android.content.Intent
import android.net.Uri
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class IncomingSharesTest {
    @Test fun textAndLinkSurviveWithNoStream() {
        val value = "제목\nhttps://example.org/page"
        val intent = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, value)
        intent.clipData = ClipData.newPlainText("label", value)
        assertEquals(SharedDraft(value, emptyList()), SharedDraft.read(intent))
    }

    @Test fun multipleStreamsKeepOrderAndIgnoreDuplicateClipData() {
        val photo = Uri.parse("content://images/1")
        val pdf = Uri.parse("content://documents/2")
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE)
            .putExtra(Intent.EXTRA_TEXT, "설명")
            .putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(photo, pdf))
        intent.clipData = ClipData.newRawUri("photo", photo)
        assertEquals(SharedDraft("설명", listOf(photo, pdf)), SharedDraft.read(intent))
        val single = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, pdf)
        assertEquals(listOf(pdf), SharedDraft.read(single).files)
        single.putExtra(Intent.EXTRA_STREAM, Uri.parse("file:///private"))
        assertThrows(IllegalStateException::class.java) { SharedDraft.read(single) }
    }
}
