package app.modori

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/** Event times: an ISO instant with an offset, or a plain date for an all-day event. */
internal object HomeWidgetTime {
    data class Moment(val at: Long, val allDay: Boolean)
    private val formats = listOf("yyyy-MM-dd'T'HH:mm:ss.SSSXXX", "yyyy-MM-dd'T'HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mmXXX")
    private val instant = Regex("""\d{4}-\d\d-\d\dT\d\d:\d\d.*(Z|[+-]\d\d:\d\d)""")
    private val date = Regex("""\d{4}-\d\d-\d\d""")
    fun parse(text: String): Moment? {
        if (date.matches(text)) return runCatching { SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(text) }.getOrNull()?.let { Moment(it.time, true) }
        if (!instant.matches(text)) return null
        return formats.firstNotNullOfOrNull { f -> runCatching { SimpleDateFormat(f, Locale.US).parse(text) }.getOrNull() }?.let { Moment(it.time, false) }
    }
    private fun day(at: Long, add: Int) = Calendar.getInstance().apply {
        timeInMillis = at
        set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        add(Calendar.DAY_OF_YEAR, add)
    }.timeInMillis
    fun tomorrow(now: Long) = day(now, 1)
    /** A row disappears at its end, its start when no end is given, or the end of an all-day date. */
    fun end(row: JSONObject): Long? {
        val start = parse(row.text("start"))
        val end = parse(row.text("end"))
        // Calendars give the day after the last one as the end of an all-day event.
        if (end != null) return end.at
        return start?.let { if (it.allDay) day(it.at, 1) else it.at }
    }
    fun today(row: JSONObject, now: Long): Boolean {
        val start = parse(row.text("start")) ?: return true
        return start.at < tomorrow(now)
    }
    /** The nearest event with a clock time that has not started. */
    fun next(rows: List<JSONObject>, now: Long): Pair<JSONObject, Moment>? =
        rows.mapNotNull { row -> parse(row.text("start"))?.let { row to it } }
            .filter { !it.second.allDay && it.second.at > now }.minByOrNull { it.second.at }
    fun label(row: JSONObject, now: Long): String {
        val start = parse(row.text("start")) ?: return ""
        if (start.allDay) return "종일"
        val pattern = if (start.at in day(now, 0) until tomorrow(now)) "HH:mm" else "M/d HH:mm"
        return SimpleDateFormat(pattern, Locale.US).format(Date(start.at))
    }
    /** Minutes in the last hour, ten-minute steps before that and days beyond one. */
    fun left(at: Long, now: Long): String {
        val minutes = (at - now + 59_999) / 60_000
        return when {
            minutes <= 1 -> "곧"
            minutes < 60 -> "${minutes}분 뒤"
            minutes < 1440 -> {
                val up = (minutes + 9) / 10 * 10
                "${up / 60}시간" + (if (up % 60 == 0L) "" else " ${up % 60}분") + " 뒤"
            }
            else -> "${(day(at, 0) - day(now, 0) + 43_200_000) / 86_400_000}일 뒤"
        }
    }
    /** The moment [left] changes next. */
    fun nextLeft(at: Long, now: Long): Long {
        val minutes = (at - now + 59_999) / 60_000
        val step = when { minutes <= 60 -> 60_000L; minutes < 1440 -> 600_000L; else -> 3_600_000L }
        return at - (at - now - 1) / step * step
    }
    fun stamp(at: Long, now: Long): String =
        SimpleDateFormat(if (at >= day(now, 0)) "HH:mm" else "M/d HH:mm", Locale.US).format(Date(at))
}

/** Draws one definition for each size the launcher may show, such as folded and unfolded. */
internal class HomeWidgetViews(private val c: Context, private val feed: JSONObject?, private val appWidget: Int, preview: String? = null) {
    private val now = System.currentTimeMillis()
    private val prefs = HomeWidgets.prefs(c)
    private val id = preview ?: prefs.getString("placed.$appWidget", null)
    private val widget = HomeWidgets.find(feed, id)
    private val nodes = widget?.optJSONArray("components").objects().associateBy { it.optString("id") }
    private val scale = c.resources.configuration.fontScale.coerceIn(0.85f, 2f)
    private val density = c.resources.displayMetrics.density
    private val style = widget?.optJSONObject("style") ?: JSONObject()
    private val background = style.optInt("background", 100).coerceIn(0, 100)
    private val tone = style.optString("text", "auto")
    private val light = tone == "light"
    /** A photo shows through the card, so the quieter text colors would be too faint on it. */
    private val strong = tone == "auto" && background < 100
    private val backing = style.optBoolean("backing")
    private var width = 0f
    private var height = 0f
    private var sizes = 1
    /** Small sizes put a toggle's words beside its icon and use a smaller countdown. */
    private var tight = false

    fun responsive(options: Bundle): RemoteViews {
        if (Build.VERSION.SDK_INT >= 31) {
            @Suppress("DEPRECATION")
            val list = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES).orEmpty().distinct().take(16)
            if (list.isNotEmpty()) {
                sizes = list.size
                return RemoteViews(list.associateWith { draw(it.width, it.height) })
            }
        }
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        return draw(if (width > 0) width.toFloat() else 320f, if (height > 0) height.toFloat() else 170f)
    }

    private fun layout(res: Int) = RemoteViews(c.packageName, res)
    /** The card look, or light text with a shadow. */
    private fun part(card: Int, over: Int) = layout(if (light) over else card)
    private fun RemoteViews.say(view: Int, value: String, role: Int = R.color.hw_text) = apply {
        setTextViewText(view, value)
        if (tone == "dark") setTextColor(view, if (role == R.color.hw_muted) MUTED else INK)
        else if (strong) tint(view, R.color.hw_text)
    }
    /** Follows the theme by itself where Android allows it. */
    private fun RemoteViews.tint(view: Int, color: Int) =
        if (Build.VERSION.SDK_INT >= 31) setColorStateList(view, "setTextColor", color) else setTextColor(view, c.getColor(color))
    /** Optional size, alignment and color from the definition. */
    private fun RemoteViews.shape(view: Int, node: JSONObject) = apply {
        if (node.has("size")) setTextViewTextSize(view, TypedValue.COMPLEX_UNIT_SP, node.optInt("size", 15).toFloat())
        when (node.optString("align")) {
            "center" -> setInt(view, "setGravity", Gravity.CENTER_HORIZONTAL)
            "end" -> setInt(view, "setGravity", Gravity.END)
        }
        runCatching { Color.parseColor(node.getString("color")) }.onSuccess { setTextColor(view, it) }
    }
    private fun fits(node: JSONObject): Boolean {
        val w = node.optJSONObject("when") ?: return true
        return width >= w.optInt("minWidth", 0) && width <= w.optInt("maxWidth", 9999) &&
            height >= w.optInt("minHeight", 0) && height <= w.optInt("maxHeight", 9999)
    }

    /** The same views as on the home screen, drawn into a picture for a list. */
    fun picture(width: Float, height: Float): Bitmap {
        // A launcher draws widgets in the phone's own theme, which brings its font.
        val themed = ContextThemeWrapper(c, if (Build.VERSION.SDK_INT >= 29) android.R.style.Theme_DeviceDefault_DayNight else android.R.style.Theme_DeviceDefault)
        val frame = FrameLayout(themed)
        val view = draw(width, height).apply(themed, frame)
        val (w, h) = (width * density).toInt() to (height * density).toInt()
        view.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, w, h)
        return Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { view.draw(Canvas(it)) }
    }

    internal fun draw(width: Float, height: Float): RemoteViews {
        this.width = width
        this.height = height
        tight = false
        val root = layout(R.layout.hw_root)
        // The launcher may reuse the old views, so every root property is set each time.
        root.removeAllViews(R.id.hw_content)
        root.setViewVisibility(R.id.hw_art, View.GONE)
        // Light text belongs on a dark card and dark text on a light one, whatever the theme is.
        root.setImageViewResource(R.id.hw_back, if (light) R.drawable.hw_card_night else if (tone == "dark") R.drawable.hw_card_day else R.drawable.hw_card)
        root.setInt(R.id.hw_back, "setImageAlpha", background * 255 / 100)
        val immutable = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        if (widget == null) {
            val message = when {
                id == null -> "위젯을 골라 주세요"
                prefs.getBoolean("offline", false) -> "서버에 연결하지 못했어요"
                else -> "불러오는 중이에요"
            }
            val body = layout(R.layout.hw_body)
            fun line(value: String) = layout(R.layout.hw_message).say(R.id.hw_text, value).apply { setInt(R.id.hw_text, "setGravity", Gravity.CENTER) }
            if (id == null || feed == null) body.addView(R.id.hw_body, line(message))
            else if (width >= 240) body.addView(R.id.hw_body, layout(R.layout.hw_deleted))
            else {
                body.addView(R.id.hw_body, line("삭제된 위젯이에요"))
                body.addView(R.id.hw_body, line("다른 위젯 고르기").apply { tint(R.id.hw_text, R.color.hw_accent) })
            }
            root.addView(R.id.hw_content, body)
            val pick = Intent(c, HomeWidgetPicker::class.java).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidget)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            root.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(c, appWidget, pick, immutable))
            return root
        }
        widget.optJSONArray("art").objects().firstOrNull(::fits)?.let { HomeWidgetArt.show(c, root, it, width, height, sizes, tone) }

        val offline = prefs.getBoolean("offline", false)
        val fetched = HomeWidgetTime.stamp(prefs.getLong("fetched", now), now)
        val note = when {
            offline -> "$fetched 기준 · 연결 안 됨"
            widget.optBoolean("stale") -> "이전 값이에요"
            else -> null
        }
        val open = Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        widget.text("open").takeIf { it.isNotEmpty() }?.let { open.putExtra("room", it) }
        root.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(c, "widget:$id".hashCode(), open, immutable))

        val space = height - (if (note == null) 0f else 10 + 16 * scale)
        val first = nodes[widget.optString("root")]
        if (first?.optString("component") == "Canvas") root.addView(R.id.hw_content, canvas(first, offline, space))
        else if (first != null) root.addView(R.id.hw_content, body(first, offline, space))
        if (note != null) {
            val line = part(R.layout.hw_note, R.layout.hwb_note).say(R.id.hw_text, note, R.color.hw_muted)
            line.setOnClickPendingIntent(R.id.hw_text, PendingIntent.getBroadcast(c, 0, Intent(c, HomeWidget::class.java).setAction(HomeWidget.REFRESH), immutable))
            root.addView(R.id.hw_content, line)
        }
        return root
    }
    private fun body(first: JSONObject, offline: Boolean, space: Float): RemoteViews {
        val body = layout(if (offline) R.layout.hw_body_dim else R.layout.hw_body)
        body.removeAllViews(R.id.hw_top)
        body.removeAllViews(R.id.hw_body)
        val all = if (first.optString("component") == "Column") children(first) else listOf(first)
        val shown = select(all, width - 32, space - 24)
        // A title stays at the top. Buttons sit in the middle of the rest and a list starts right below.
        val title = shown.firstOrNull { it.optString("component") == "Heading" }?.takeIf { it === shown.first() && shown.size > 1 }
        if (title != null) body.addView(R.id.hw_top, views(title, width - 32, 0f).single())
        val rest = if (title == null) shown else shown.drop(1)
        if (rest.any { it.optString("component") in listOf("List", "Countdown") } && title != null) body.setInt(R.id.hw_body, "setGravity", Gravity.TOP)
        val left = space - 24 - (title?.let { cost(it, width - 32) } ?: 0f)
        for (view in column(rest, width - 32, left)) body.addView(R.id.hw_body, view)
        return body
    }
    private fun canvas(first: JSONObject, offline: Boolean, space: Float): RemoteViews {
        val canvas = layout(if (offline) R.layout.hw_canvas_dim else R.layout.hw_canvas)
        canvas.removeAllViews(R.id.hw_body)
        for (child in children(first)) {
            val box = child.optJSONArray("box") ?: continue
            fun at(i: Int) = box.optDouble(i, 0.0).toFloat() / 100
            val (w, h) = width * at(2) to space * at(3)
            val frame = layout(R.layout.hw_box)
            frame.removeAllViews(R.id.hw_children)
            fun px(v: Float) = (v * density).toInt()
            frame.setViewPadding(
                R.id.hw_frame, px(width * at(0)), px(space * at(1)),
                px(width * (1 - at(0) - at(2)).coerceAtLeast(0f)), px(space * (1 - at(1) - at(3)).coerceAtLeast(0f)),
            )
            tight = false
            for (view in column(select(listOf(child), w, h), w, h)) frame.addView(R.id.hw_children, view)
            canvas.addView(R.id.hw_body, frame)
        }
        return canvas
    }
    private fun children(node: JSONObject): List<JSONObject> {
        val ids = node.optJSONArray("children") ?: return emptyList()
        return (0 until ids.length()).mapNotNull { nodes[ids.optString(it)] }.filter(::fits)
            // Without words for an empty list, a list that has nothing left takes no space.
            .filterNot { it.optString("component") == "List" && it.text("empty").isEmpty() && it.has("skip") && rows(it).isEmpty() }
    }

    private fun cost(node: JSONObject, width: Float): Float = padding(node) + when (node.optString("component")) {
        "Column" -> children(node).sumOf { cost(it, width).toDouble() }.toFloat()
        "Row" -> children(node).let { list ->
            val each = list.map { cost(it, width / list.size.coerceAtLeast(1)) }
            if (beside(list, width)) each.maxOrNull() ?: 0f else each.sum()
        }
        "Heading" -> 6 + 17 * scale * node.optInt("size", 13) / 13
        "KeyValue" -> 8 + 20 * scale
        "Progress" -> 20 + 18 * scale
        "Countdown" -> (if (tight) 28 else 35) * scale * node.optInt("size", 28) / 28 + (if (node.text("label").isEmpty()) 0f else 17 * scale) +
            (if (stacked(node, width)) 21 * scale else 0f) + (if (tight) 0 else 15)
        "Toggle" -> if (node.optString("look") == "area") 24f else (if (tight) maxOf(48f, 35 * scale) else 62 + 35 * scale) + (if (wraps(node, width)) 16 * scale else 0f)
        "Button" -> if (node.optString("look") == "area") 24f else 50f
        "List" -> ROW * scale
        else -> 4 + 20 * scale * node.optInt("size", 15) / 15
    }
    private fun wraps(node: JSONObject, width: Float) = node.optBoolean("enabled", true) && width - (if (tight) 48 else 0) < 90 * scale &&
        HomeWidgets.state(c, id!!, node, now) == "failed"
    private fun padding(node: JSONObject) = if (backing && node.optString("component") in BACKED) 16f else 0f
    private fun beside(list: List<JSONObject>, width: Float) = width >= list.size * (if (tight) 96 else 60)
    /** The event goes below the time left when there is no room for both side by side. */
    private fun stacked(node: JSONObject, width: Float): Boolean {
        if (!node.has("items")) return false
        val (event, at) = upcoming(node) ?: return width < 240
        return width < 240 || measure(HomeWidgetTime.left(at.at, now), MIN_CLOCK + 4) > width - beside(event)
    }
    private fun beside(event: JSONObject) =
        16 + measure(HomeWidgetTime.label(event, now), 14f) + measure(event.text("title"), 16f).coerceAtMost(150f)
    private fun scaled(sp: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, c.resources.displayMetrics)
    /** Width in dp. The margin covers a phone maker's wider font. */
    private fun measure(text: String, size: Float): Float {
        val paint = Paint().apply { typeface = Typeface.DEFAULT_BOLD; textSize = scaled(size) }
        return paint.measureText(text) / density * 1.06f
    }

    /** Uses the small look first, then leaves out titles and extras that do not fit. */
    private fun select(all: List<JSONObject>, width: Float, height: Float): List<JSONObject> {
        val shown = all.toMutableList()
        fun total() = shown.sumOf { cost(it, width).toDouble() }
        if (total() > height) tight = true
        while (total() > height && shown.size > 1) {
            val extra = shown.firstOrNull { it.optString("component") in listOf("Heading", "Text") }
                ?: shown.lastOrNull { it.optString("component") in listOf("List", "KeyValue", "Progress") } ?: break
            shown.remove(extra)
        }
        return shown
    }
    /** Lists take the space that is left. */
    private fun column(shown: List<JSONObject>, width: Float, height: Float): List<RemoteViews> {
        val total = shown.sumOf { cost(it, width).toDouble() }
        val lists = shown.count { it.optString("component") == "List" }
        val spare = (height - total).coerceAtLeast(0.0).toFloat() / lists.coerceAtLeast(1)
        return shown.mapIndexed { at, node ->
            val space = cost(node, width) - padding(node) + if (node.optString("component") == "List") spare else 0f
            val views = if (node.optString("component") == "Countdown") listOf(countdown(node, width, at < shown.lastIndex && !tight)) else views(node, width, space)
            if (!backing || node.optString("component") !in BACKED) views
            else listOf(layout(R.layout.hw_backed).apply {
                setInt(R.id.hw_children, "setBackgroundResource", when (tone) { "light" -> R.drawable.hwb_backing; "dark" -> R.drawable.hw_backing_light; else -> R.drawable.hw_backing })
                removeAllViews(R.id.hw_children)
                views.forEach { addView(R.id.hw_children, it) }
            })
        }.flatten()
    }

    private fun views(node: JSONObject, width: Float, space: Float): List<RemoteViews> = when (node.optString("component")) {
        "Column" -> column(children(node), width, space)
        "Row" -> {
            val list = children(node)
            // Buttons stay side by side when stacking them would cut one off.
            if (!beside(list, width) && list.sumOf { cost(it, width).toDouble() } <= space) column(list, width, space)
            else listOf(layout(R.layout.hw_row).apply {
                removeAllViews(R.id.hw_children)
                for (child in list) {
                    val cell = layout(R.layout.hw_cell)
                    cell.removeAllViews(R.id.hw_children)
                    for (view in column(listOf(child), width / list.size, space)) cell.addView(R.id.hw_children, view)
                    addView(R.id.hw_children, cell)
                }
            })
        }
        "Heading" -> listOf(part(R.layout.hw_heading, R.layout.hwb_heading).say(R.id.hw_text, node.text("text"), R.color.hw_muted).shape(R.id.hw_text, node))
        "Text" -> listOf(part(R.layout.hw_text, R.layout.hwb_text).say(R.id.hw_text, node.text("text")).shape(R.id.hw_text, node))
        "KeyValue" -> listOf(part(R.layout.hw_pair, R.layout.hwb_pair).say(R.id.hw_text, node.text("key"), R.color.hw_muted).say(R.id.hw_value, node.text("value")))
        "Progress" -> {
            val value = node.optDouble("value", 0.0).coerceIn(0.0, 100.0).toInt()
            listOf(part(R.layout.hw_progress, R.layout.hwb_progress).say(R.id.hw_text, node.text("label"), R.color.hw_muted).say(R.id.hw_value, "$value%")
                .apply { setProgressBar(R.id.hw_bar, 100, value, false) })
        }
        "List" -> list(node, width, space)
        "Countdown" -> listOf(countdown(node, width, false))
        "Toggle" -> listOf(toggle(node, width))
        "Button" -> listOf(button(node))
        else -> emptyList()
    }

    private fun rows(node: JSONObject): List<JSONObject> {
        val today = node.optString("day") == "today"
        val coming = node.optJSONArray("items").objects()
            .filter { (HomeWidgetTime.end(it) ?: Long.MAX_VALUE) > now && (!today || HomeWidgetTime.today(it, now)) }
            .sortedBy { HomeWidgetTime.parse(it.text("start"))?.at ?: Long.MAX_VALUE }
        // The event already shown by a countdown does not appear twice.
        val next = if (node.optString("skip") == "next") next(coming)?.first else null
        return coming.filter { it !== next }
    }
    private fun list(node: JSONObject, width: Float, space: Float): List<RemoteViews> {
        val rows = rows(node)
        if (rows.isEmpty()) {
            return listOf(part(R.layout.hw_message, R.layout.hwb_message).say(R.id.hw_text, node.text("empty").ifEmpty { "표시할 내용이 없어요" }, R.color.hw_muted))
        }
        val wanted = minOf(rows.size, node.optInt("max", 20))
        val roomy = wanted * 44 * scale <= space
        val count = if (roomy) wanted else minOf((space / (ROW * scale)).toInt().coerceAtLeast(1), wanted)
        return rows.take(count).map { row ->
            (if (roomy) part(R.layout.hw_item, R.layout.hwb_item) else part(R.layout.hw_item_tight, R.layout.hwb_item_tight)).apply {
                say(R.id.hw_text, row.text("title"))
                val time = HomeWidgetTime.label(row, now)
                say(R.id.hw_time, time, R.color.hw_muted)
                setViewVisibility(R.id.hw_time, if (time.isEmpty()) View.GONE else View.VISIBLE)
                say(R.id.hw_value, row.text("detail"), R.color.hw_muted)
                setViewVisibility(R.id.hw_value, if (width < 240 || row.text("detail").isEmpty()) View.GONE else View.VISIBLE)
            }
        }
    }
    private fun next(rows: List<JSONObject>) = HomeWidgetTime.next(rows, now)

    private fun upcoming(node: JSONObject) =
        if (node.has("items")) next(node.optJSONArray("items").objects().filter { node.optString("day") != "today" || HomeWidgetTime.today(it, now) })
        else HomeWidgetTime.parse(node.text("value"))?.takeIf { it.at > now }?.let { JSONObject() to it }
    private fun countdown(node: JSONObject, width: Float, divider: Boolean): RemoteViews {
        val next = upcoming(node)
        if (next == null) return part(R.layout.hw_message, R.layout.hwb_message).say(R.id.hw_text, node.text("empty").ifEmpty { "—" }, R.color.hw_muted)
        val stacked = stacked(node, width)
        val left = HomeWidgetTime.left(next.second.at, now)
        val room = width - (if (padding(node) > 0) 24 else 0) - (if (stacked || !node.has("items")) 0f else beside(next.first))
        // The time left is never cut off. It gets smaller instead.
        var size = node.optInt("size", 28).let { if (tight) it * 20f / 28 else it.toFloat() }
        while (size > MIN_CLOCK && measure(left, size) > room) size -= 1
        return part(R.layout.hw_countdown, R.layout.hwb_countdown).apply {
            say(R.id.hw_text, node.text("label"), R.color.hw_muted)
            setViewVisibility(R.id.hw_text, if (node.text("label").isEmpty()) View.GONE else View.VISIBLE)
            say(R.id.hw_clock, left)
            shape(R.id.hw_clock, node)
            // Fixed for this width, so a later font size change cannot cut it off before the next drawing.
            setTextViewTextSize(R.id.hw_clock, TypedValue.COMPLEX_UNIT_DIP, scaled(size) / density)
            val title = next.first.text("title")
            val time = HomeWidgetTime.label(next.first, now)
            say(R.id.hw_time, time)
            if (tone == "dark") setTextColor(R.id.hw_time, c.getColor(R.color.hw_accent))
            say(R.id.hw_value, title)
            say(R.id.hw_below, "$time $title".trim())
            for (view in listOf(R.id.hw_time, R.id.hw_value)) setViewVisibility(view, if (stacked || title.isEmpty()) View.GONE else View.VISIBLE)
            setViewVisibility(R.id.hw_below, if (stacked && title.isNotEmpty()) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.hw_divider, if (divider) View.VISIBLE else View.GONE)
        }
    }

    private fun toggle(node: JSONObject, width: Float): RemoteViews {
        val on = node.optBoolean("value")
        val state = HomeWidgets.state(c, id!!, node, now)
        val words = if (on) "켜짐" else "꺼짐"
        val enabled = node.optBoolean("enabled", true)
        val detail = when {
            state == "pending" -> "바꾸는 중"
            !enabled -> "연결 끊김"
            state == "failed" -> "바꾸지 못했어요"
            else -> words
        }
        val spoken = if (state == "failed" && enabled) "$words, $detail" else detail
        val action = node.optString(if (on) "off" else "on").takeIf { enabled && state != "pending" }
        if (node.optString("look") == "area") return area(node, if (detail == words) "" else detail, spoken, action)
        return part(if (tight) R.layout.hw_toggle_tight else R.layout.hw_toggle, if (tight) R.layout.hwb_toggle_tight else R.layout.hwb_toggle).apply {
            say(R.id.hw_text, node.text("label"))
            // Split at the space, so that a narrow or enlarged label never loses its end.
            val narrow = width - (if (tight) 48 else 0) < 90 * scale
            val shown = when {
                !narrow || state != "failed" || !enabled -> detail
                // At the largest font sizes even half of it is too wide. The spoken text stays complete.
                4 * 12 * scale * 0.83f > width - 6 - (if (tight) 48 else 0) -> "실패"
                else -> detail.replace(" ", "\n")
            }
            say(R.id.hw_value, shown, R.color.hw_muted)
            if (state == "failed" && enabled) tint(R.id.hw_value, if (light) R.color.hwb_danger else R.color.hw_danger)
            val lit = on && enabled
            setInt(R.id.hw_icon, "setBackgroundResource", if (lit) R.drawable.hw_on else if (light) R.drawable.hwb_off else R.drawable.hw_off)
            setImageViewResource(R.id.hw_icon, if (node.optString("icon") == "light") R.drawable.hw_icon_light else R.drawable.hw_icon_power)
            val ink = if (lit) R.color.hw_on_icon else if (light) R.color.hwb_text else R.color.hw_muted
            if (Build.VERSION.SDK_INT >= 31) setColorStateList(R.id.hw_icon, "setImageTintList", ink)
            else setInt(R.id.hw_icon, "setColorFilter", c.getColor(ink))
            if (!enabled) setInt(R.id.hw_icon, "setImageAlpha", 110)
            if (lit && state == "idle" && !light && !strong) tint(R.id.hw_value, R.color.hw_on_word)
            press(node, spoken, action)
        }
    }
    private fun button(node: JSONObject): RemoteViews {
        val state = HomeWidgets.state(c, id!!, node, now)
        val detail = when (state) { "pending" -> "처리하는 중"; "failed" -> "처리하지 못했어요"; else -> "" }
        val action = node.optString("action").takeIf { state != "pending" }
        if (node.optString("look") == "area") return area(node, detail, detail, action)
        return layout(if (node.optBoolean("primary")) R.layout.hw_button_primary else R.layout.hw_button).apply {
            setTextViewText(R.id.hw_text, detail.ifEmpty { node.text("label") })
            press(node, detail, action)
        }
    }
    /** Only a touch target, for a button that the picture already shows. A result still appears in words. */
    private fun area(node: JSONObject, detail: String, spoken: String, action: String?) = part(R.layout.hw_area, R.layout.hwb_area).apply {
        say(R.id.hw_value, detail)
        setViewVisibility(R.id.hw_value, if (detail.isEmpty()) View.GONE else View.VISIBLE)
        press(node, spoken, action)
    }
    private fun RemoteViews.press(node: JSONObject, detail: String, action: String?) {
        setContentDescription(R.id.hw_control, listOf(node.text("label"), detail).filter { it.isNotEmpty() }.joinToString(", "))
        val control = node.optString("id")
        // A pending control still swallows the touch so that the app does not open by accident.
        val tap = Intent(c, HomeWidget::class.java).setAction(if (action == null) HomeWidget.REFRESH else HomeWidget.TAP)
            .setData(Uri.Builder().scheme("modori-widget").authority("tap").appendPath(id).appendPath(control).appendPath(action ?: "-").build())
            .putExtra("widget", id).putExtra("control", control).putExtra("action", action)
        setOnClickPendingIntent(R.id.hw_control, PendingIntent.getBroadcast(c, 0, tap, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
    }
    private companion object {
        const val ROW = 32f
        const val MIN_CLOCK = 14f
        const val INK = 0xFF141414.toInt()
        const val MUTED = 0xFF5A5751.toInt()
        val BACKED = listOf("Heading", "Text", "KeyValue", "Progress", "List", "Countdown")
    }
}
