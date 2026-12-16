package app.modori

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.math.roundToInt

internal object VideoThumbnail {
    // Limit simultaneous native decoders while scrolling a long conversation.
    private val worker = Executors.newSingleThreadExecutor()

    fun request(url: String, finish: (ByteArray?) -> Unit) {
        worker.execute {
            finish(runCatching { decode(url) }.getOrNull())
        }
    }

    fun bounds(w: Int, h: Int): Pair<Int, Int> {
        require(w > 0 && h > 0)
        val scale = minOf(1.0, 560.0 / maxOf(w, h))
        return maxOf(1, (w * scale).roundToInt()) to maxOf(1, (h * scale).roundToInt())
    }

    private fun decode(url: String): ByteArray? {
        val uri = Uri.parse(url)
        require(uri.scheme == "https" && uri.host?.endsWith(".ts.net") == true && uri.userInfo == null &&
            uri.encodedPath?.matches(Regex("/v1/files/[a-zA-Z0-9_-]+")) == true && uri.query == null && uri.fragment == null)
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(url, mapOf("android-allow-cross-domain-redirect" to "0"))
            val (w, h) = bounds(
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 560,
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 560
            )
            val frame = if (Build.VERSION.SDK_INT >= 27) {
                retriever.getScaledFrameAtTime(-1, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, w, h)
            } else {
                retriever.frameAtTime?.let { bitmap ->
                    Bitmap.createScaledBitmap(bitmap, w, h, true).also { if (it !== bitmap) bitmap.recycle() }
                }
            } ?: return null
            try {
                val output = ByteArrayOutputStream()
                if (!frame.compress(Bitmap.CompressFormat.JPEG, 80, output)) return null
                return output.toByteArray()
            } finally { frame.recycle() }
        } finally { retriever.release() }
    }
}
