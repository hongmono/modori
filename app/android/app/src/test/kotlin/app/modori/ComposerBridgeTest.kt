package app.modori

import android.content.ClipData
import android.net.Uri
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.ByteArrayOutputStream
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class ComposerBridgeTest {
    @Test fun posterDecodingIsBoundedInBothOrientations() {
        assertEquals(560 to 315, VideoThumbnail.bounds(3840, 2160))
        assertEquals(315 to 560, VideoThumbnail.bounds(1080, 1920))
        assertEquals(180 to 120, VideoThumbnail.bounds(180, 120))
        assertThrows(IllegalArgumentException::class.java) { VideoThumbnail.bounds(0, 200) }
    }

    @Test fun onlyGrantedDocumentsAreImported() {
        val clip = ClipData.newPlainText("text", "hello")
        assertTrue(DraftImports.files(clip).isEmpty())
        val image = Uri.parse("content://pictures/1")
        val doc = Uri.parse("content://drive/2")
        for (uri in listOf(image, Uri.parse("file:///data/private"), doc, Uri.parse("https://example.com"))) {
            clip.addItem(ClipData.Item(uri))
        }
        assertEquals(listOf(image, doc), DraftImports.files(clip))
    }

    @Test fun imeBytesRemainReadableAfterTheKeyboardReleasesItsUri() {
        val context = RuntimeEnvironment.getApplication()
        val bytes = byteArrayOf(1, 2, 3)
        val uri = Uri.parse("content://keyboard/expired")
        val result = DraftImports.copyFiles(context, listOf(uri), bytes, "image/png", 1).single()
        val file = File(result.getValue("path"))
        assertTrue(file.path.startsWith(File(context.cacheDir, "composer").path + "/"))
        assertTrue(result.getValue("name").endsWith(".png"))
        assertArrayEquals(bytes, file.readBytes())
        assertThrows(IllegalArgumentException::class.java) {
            DraftImports.copyFiles(context, listOf(uri, uri), bytes, "image/png", 1)
        }
    }

    @Test fun largeStreamsStopAtTheBudget() {
        val output = ByteArrayOutputStream()
        assertThrows(IllegalArgumentException::class.java) {
            DraftImports.copy(ByteArray(80000).inputStream(), output, 70000)
        }
        assertTrue(output.size() <= 70000)
    }
}
