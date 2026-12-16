package app.modori

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.util.LruCache
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * The picture layer. The SVG stays on the phone and is drawn here at the exact size of the
 * widget, so it also works offline, after folding and in a dark theme. The Rust renderer
 * runs no script and reads no file or address.
 */
internal object HomeWidgetArt {
    /** Android refuses a widget whose pictures take more than about 1.5 screens of memory. */
    private const val BUDGET = 8 * 1024 * 1024
    private val colors = mapOf(
        "surface" to R.color.hw_card, "text" to R.color.hw_text, "muted" to R.color.hw_muted,
        "accent" to R.color.hw_accent, "line" to R.color.hw_line,
    )
    private val drawn = object : LruCache<String, Bitmap>(BUDGET) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }
    private fun folder(c: Context) = File(c.filesDir, "widget-art")
    private fun file(c: Context, key: String) = File(folder(c), key.filter { it.isLetterOrDigit() } + ".svg")

    /** Gets new pictures before the feed that names them is saved. A missing one keeps the old picture. */
    fun fetch(c: Context, base: String, old: JSONObject?, next: JSONObject) {
        val used = mutableSetOf<String>()
        for (widget in HomeWidgets.list(next)) {
            val before = HomeWidgets.find(old, widget.optString("id"))?.optJSONArray("art").objects()
            widget.optJSONArray("art").objects().forEachIndexed { at, art ->
                val target = file(c, art.optString("key"))
                if (!target.exists()) runCatching {
                    val path = "widgets/${Uri.encode(widget.optString("id"))}/art/${Uri.encode(art.optString("key"))}"
                    val svg = HubAlerts.request(base, path).getString("svg")
                    folder(c).mkdirs()
                    val part = File(folder(c), "${target.name}.part")
                    part.writeText(svg)
                    check(part.renameTo(target))
                }.onFailure { before.getOrNull(at)?.optString("key")?.let { art.put("key", it) } }
                used += file(c, art.optString("key")).name
            }
        }
        folder(c).listFiles()?.filter { it.name !in used }?.forEach { it.delete() }
    }

    fun show(c: Context, views: RemoteViews, art: JSONObject, width: Float, height: Float, sizes: Int, tone: String) {
        val file = file(c, art.optString("key"))
        val svg = runCatching { file.readText() }.getOrNull() ?: return
        val themed = tone == "auto" && colors.keys.any { "{{$it}}" in svg }
        val both = themed && Build.VERSION.SDK_INT >= 31
        val night = when (tone) {
            "light" -> true
            "dark" -> false
            else -> c.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        }
        val share = BUDGET / sizes.coerceAtLeast(1) / (if (both) 2 else 1)
        val scale = min(c.resources.displayMetrics.density, sqrt(share / (4 * width * height)))
        fun bitmap(dark: Boolean): Bitmap? {
            val key = "${file.name} $width $height $scale $dark"
            return drawn.get(key) ?: runCatching { draw(c, svg, dark, width, height, scale) }.getOrNull()?.also { drawn.put(key, it) }
        }
        val first = bitmap(if (both) false else night) ?: return
        if (both) views.setIcon(R.id.hw_art, "setImageIcon", Icon.createWithBitmap(first), Icon.createWithBitmap(bitmap(true) ?: first))
        else views.setImageViewBitmap(R.id.hw_art, first)
        views.setViewVisibility(R.id.hw_art, View.VISIBLE)
        views.setContentDescription(R.id.hw_art, art.text("alt").ifEmpty { null })
    }

    private fun draw(c: Context, svg: String, dark: Boolean, width: Float, height: Float, scale: Float): Bitmap {
        val mode = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
        val theme = c.createConfigurationContext(Configuration(c.resources.configuration).apply {
            uiMode = uiMode and Configuration.UI_MODE_NIGHT_MASK.inv() or mode
        })
        var text = svg
        for ((name, color) in colors) text = text.replace("{{$name}}", String.format("#%06X", theme.resources.getColor(color, null) and 0xFFFFFF))
        val fonts = if ("<text" !in text) emptyArray() else FONTS.mapNotNull { name ->
            runCatching { c.assets.open("flutter_assets/assets/fonts/Pretendard-$name.otf").use { it.readBytes() } }.getOrNull()
        }.toTypedArray()
        val pixels = BackgroundCore.draw(text, width, height, scale, fonts)
        val bitmap = Bitmap.createBitmap((width * scale).roundToInt(), (height * scale).roundToInt(), Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
        // From Android 12 the layout cuts the picture to the card's corners.
        if (Build.VERSION.SDK_INT >= 31) return bitmap
        val radius = c.resources.getDimension(R.dimen.hw_radius) / c.resources.displayMetrics.density * scale
        return Bitmap.createBitmap(bitmap.width, bitmap.height, Bitmap.Config.ARGB_8888).also {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP) }
            Canvas(it).drawRoundRect(0f, 0f, it.width.toFloat(), it.height.toFloat(), radius, radius, paint)
        }
    }
    private val FONTS = listOf("Regular", "Medium", "SemiBold", "Bold")
}
