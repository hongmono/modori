package app.modori

import android.app.Activity
import android.app.AlarmManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentCallbacks
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.ImageView
import android.widget.ListView
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

/**
 * Saved widgets and taps. The hub sends finished values, so everything here also works
 * from the last copy when the hub cannot be reached. Nothing in this path starts the AI.
 */
object HomeWidgets {
    /** The hub withdraws an unfinished command after 20 seconds. */
    internal const val TAP_MS = 30_000L
    internal const val FAILED_MS = 60_000L
    private const val START_MS = 10_000L
    private val lock = Any()

    internal fun prefs(c: Context) = c.getSharedPreferences("home-widgets", Context.MODE_PRIVATE)
    private fun base(c: Context) = HubAlerts.prefs(c).getString("base", "").orEmpty()
    private fun provider(c: Context) = ComponentName(c, HomeWidget::class.java)
    internal fun placed(c: Context): IntArray =
        AppWidgetManager.getInstance(c)?.getAppWidgetIds(provider(c)) ?: intArrayOf()

    /** The last list from the current server only. */
    internal fun feed(c: Context): JSONObject? {
        val prefs = prefs(c)
        if (prefs.getString("base", "") != base(c)) return null
        return prefs.getString("feed", null)?.let { runCatching { JSONObject(it) }.getOrNull() }
    }
    internal fun list(feed: JSONObject?): List<JSONObject> = feed?.optJSONArray("widgets").objects()
    internal fun find(feed: JSONObject?, id: String?) = list(feed).firstOrNull { it.optString("id") == id }

    fun bind(c: Context, appWidget: Int, id: String) {
        prefs(c).edit().putString("placed.$appWidget", id).commit()
        draw(c, intArrayOf(appWidget))
        HomeWidgetJob.periodic(c)
        HomeWidgetJob.refresh(c)
    }
    fun removed(c: Context, ids: IntArray) {
        val edit = prefs(c).edit()
        ids.forEach { edit.remove("placed.$it") }
        edit.apply()
    }

    /** A new font size changes what fits. Without a running process the next refresh catches up. */
    private var fontScale = 0f
    private val settings = object : ComponentCallbacks {
        override fun onConfigurationChanged(config: Configuration) {
            if (config.fontScale != fontScale) app?.let { c -> thread { draw(c) } }
        }
        @Deprecated("Deprecated in Java") override fun onLowMemory() {}
    }
    private var app: Context? = null
    @Synchronized private fun watchSettings(c: Context) {
        fontScale = c.resources.configuration.fontScale
        if (app == null) app = c.applicationContext?.also { it.registerComponentCallbacks(settings) }
    }

    fun draw(c: Context, ids: IntArray = placed(c)) {
        if (ids.isEmpty()) return
        watchSettings(c)
        val manager = AppWidgetManager.getInstance(c) ?: return
        val feed = feed(c)
        for (id in ids) {
            runCatching { manager.updateAppWidget(id, HomeWidgetViews(c, feed, id).responsive(manager.getAppWidgetOptions(id))) }
        }
        redraw(c, nextChange(c, feed, placed(c)))
    }

    /**
     * This alarm never wakes the phone. While the screen is off it waits, then runs once when
     * the phone wakes, so a minute countdown costs nothing in a pocket.
     */
    private fun redraw(c: Context, at: Long) = c.getSystemService(AlarmManager::class.java).set(AlarmManager.RTC, at + 200, redrawing(c))
    private fun redrawing(c: Context) = PendingIntent.getBroadcast(
        c, 0, Intent(c, HomeWidget::class.java).setAction(HomeWidget.REDRAW), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    fun stop(c: Context) {
        c.getSystemService(AlarmManager::class.java).cancel(redrawing(c))
        HomeWidgetJob.cancel(c)
    }

    /** Only widgets that show time or a tap result change by themselves. The others stay as they are. */
    internal fun tick(c: Context) {
        val feed = feed(c)
        val prefs = prefs(c)
        val ids = placed(c).filter { placed ->
            val id = prefs.getString("placed.$placed", null)
            find(feed, id)?.optJSONArray("components").objects().any {
                it.optString("component") in listOf("List", "Countdown") || it.optString("state") in listOf("pending", "failed") || prefs.contains(tapKey(id!!, it.optString("id")))
            }
        }
        if (ids.isEmpty()) redraw(c, nextChange(c, feed, placed(c))) else draw(c, ids.toIntArray())
    }

    /** When saved content changes by itself: an event passes, the day ends or a tap result expires. */
    private fun nextChange(c: Context, feed: JSONObject?, ids: IntArray): Long {
        val now = System.currentTimeMillis()
        val times = mutableListOf(HomeWidgetTime.tomorrow(now))
        val prefs = prefs(c)
        for (id in ids.map { prefs.getString("placed.$it", null) }.distinct()) {
            for (node in find(feed, id)?.optJSONArray("components").objects()) {
                for (row in node.optJSONArray("items").objects()) {
                    HomeWidgetTime.parse(row.text("start"))?.let { times += it.at }
                    times += HomeWidgetTime.end(row) ?: continue
                }
                if (node.optString("component") == "Countdown") {
                    val at = if (node.has("items")) HomeWidgetTime.next(node.optJSONArray("items").objects(), now)?.second?.at
                    else HomeWidgetTime.parse(node.text("value"))?.at?.takeIf { it > now }
                    if (at != null) times += HomeWidgetTime.nextLeft(at, now)
                }
                if (node.optString("state") in listOf("pending", "failed")) times += prefs.getLong("fetched", 0) + FAILED_MS
            }
        }
        for ((key, value) in prefs.all) {
            if (!key.startsWith("tap.")) continue
            val tap = runCatching { JSONObject(value as String) }.getOrNull() ?: continue
            times += tap.optLong("at") + if (tap.optBoolean("failed")) FAILED_MS else TAP_MS
        }
        return times.filter { it > now }.min()
    }

    // Keeps a slow old answer from replacing a newer one.
    private fun fetch(c: Context, ask: Boolean = false): JSONObject = synchronized(lock) {
        val base = base(c)
        try {
            val next = HubAlerts.request(base, if (ask) "widgets?refresh=1" else "widgets")
            check(next.optJSONArray("widgets") != null && base == base(c))
            HomeWidgetArt.fetch(c, base, feed(c), next)
            prefs(c).edit().putString("base", base).putString("feed", next.toString())
                .putLong("fetched", System.currentTimeMillis()).putBoolean("offline", false).commit()
            next
        } catch (e: Exception) {
            prefs(c).edit().putBoolean("offline", true).commit()
            throw e
        }
    }
    /** Returns false when the hub could not be reached. The widgets then show the last time. */
    fun refresh(c: Context, ask: Boolean): Boolean {
        val result = runCatching {
            if (fetch(c, ask).optBoolean("refreshing")) {
                draw(c)
                Thread.sleep(2000)
                fetch(c)
            }
        }
        draw(c)
        // Comes back soon after a connection returns: 1, 2, 4, then 8 minutes apart.
        val failures = if (result.isSuccess) 0 else prefs(c).getInt("failures", 0) + 1
        prefs(c).edit().putInt("failures", failures).apply()
        if (failures > 0 && placed(c).isNotEmpty()) HomeWidgetJob.retry(c, 60_000L shl (failures - 1).coerceAtMost(3))
        return result.isSuccess
    }
    /** Set ask only when no change signal led here. Asking changes the source, which signals again. */
    fun refreshIfPlaced(context: Context, ask: Boolean = true) {
        val c = context.applicationContext
        if (placed(c).isNotEmpty()) HomeWidgetJob.refresh(c, ask)
    }
    /** Runs on Firebase's worker thread. */
    fun pushed(c: Context) {
        if (placed(c).isNotEmpty()) refresh(c, false)
    }

    private fun tapKey(widget: String, control: String) = "tap.$widget/$control"
    /** pending, failed or idle. A local tap wins until the hub has answered it. */
    internal fun state(c: Context, widget: String, node: JSONObject, now: Long = System.currentTimeMillis()): String {
        val prefs = prefs(c)
        val tap = prefs.getString(tapKey(widget, node.optString("id")), null)?.let { JSONObject(it) }
        if (tap != null) {
            val age = now - tap.optLong("at")
            if (tap.optBoolean("failed")) { if (age in 0 until FAILED_MS) return "failed" }
            else if (age in 0 until TAP_MS) return "pending"
            else if (age in TAP_MS until TAP_MS + FAILED_MS) return "failed"
        }
        val saved = node.optString("state")
        return if (saved in listOf("pending", "failed") && now - prefs.getLong("fetched", 0) < FAILED_MS) saved else "idle"
    }

    internal fun tap(c: Context, widget: String, control: String, action: String) {
        val now = System.currentTimeMillis()
        val node = find(feed(c), widget)?.optJSONArray("components").objects().firstOrNull { it.optString("id") == control }
        if (node == null || state(c, widget, node, now) == "pending") return
        prefs(c).edit().putString(tapKey(widget, control), JSONObject().put("at", now).toString()).commit()
        draw(c)
        if (!HomeWidgetJob.tap(c, widget, control, action, now)) finish(c, widget, control, now, false)
    }
    private fun finish(c: Context, widget: String, control: String, at: Long, ok: Boolean) {
        val key = tapKey(widget, control)
        val current = prefs(c).getString(key, null)?.let { JSONObject(it).optLong("at") }
        if (current == at) {
            val edit = prefs(c).edit()
            if (ok) edit.remove(key)
            else edit.putString(key, JSONObject().put("at", System.currentTimeMillis()).put("failed", true).toString())
            edit.commit()
        }
        draw(c)
    }
    /** Sends once, then waits for the state reported by the source. Never repeats a command. */
    internal fun perform(c: Context, widget: String, control: String, action: String, at: Long) {
        // Android may run the job late. An old tap must not move a real device.
        if (System.currentTimeMillis() - at !in 0..START_MS) return finish(c, widget, control, at, false)
        val sent = runCatching {
            HubAlerts.request(base(c), "widgets/${Uri.encode(widget)}/actions", JSONObject().put("action", action))
        }.isSuccess
        var ok = false
        while (System.currentTimeMillis() - at < TAP_MS - 5000) {
            val feed = runCatching { fetch(c) }.getOrNull()
            if (feed == null) {
                if (!sent) break
                Thread.sleep(1500)
                continue
            }
            val state = find(feed, widget)?.optJSONArray("components").objects()
                .firstOrNull { it.optString("id") == control }?.optString("state")
            if (state == "pending") {
                Thread.sleep(700)
                continue
            }
            ok = sent && state == "idle"
            break
        }
        finish(c, widget, control, at, ok)
    }

    /** The in-app list. Network work stays off the platform thread. */
    fun attach(c: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "modori/widgets").setMethodCallHandler { call, result ->
            when (call.method) {
                "list" -> thread {
                    val feed = runCatching { fetch(c) }
                    val manager = AppWidgetManager.getInstance(c)
                    val saved = feed(c)
                    Handler(Looper.getMainLooper()).post {
                        val widgets = list(saved).map {
                            mapOf(
                                "id" to it.optString("id"), "title" to it.optString("title"), "about" to about(it),
                                "background" to (it.optJSONObject("style")?.optInt("background", 100) ?: 100), "preview" to preview(c, saved, it),
                            )
                        }
                        result.success(mapOf(
                            "online" to feed.isSuccess, "widgets" to widgets,
                            "canPin" to (Build.VERSION.SDK_INT >= 26 && manager?.isRequestPinAppWidgetSupported == true),
                        ))
                    }
                }
                "style" -> thread {
                    val ok = runCatching {
                        val body = JSONObject().put("background", call.argument<String>("background"))
                        HubAlerts.request(base(c), "widgets/${Uri.encode(call.argument<String>("id"))}/style", body)
                    }.isSuccess
                    if (ok) refresh(c, false)
                    Handler(Looper.getMainLooper()).post { result.success(ok) }
                }
                "pin" -> result.success(pin(c, call.arguments as String))
                "changed" -> { refreshIfPlaced(c, ask = false); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }
    /** The names of its switches, when it has any. */
    internal fun about(widget: JSONObject) = widget.optJSONArray("components").objects()
        .filter { it.optString("component") == "Toggle" }.joinToString(", ") { it.text("label") }
    /** A 2x2 widget from the same renderer. */
    internal fun picture(c: Context, feed: JSONObject?, widget: JSONObject) =
        runCatching { HomeWidgetViews(c, feed, AppWidgetManager.INVALID_APPWIDGET_ID, widget.optString("id")).picture(168f, 150f) }.getOrNull()
    private fun preview(c: Context, feed: JSONObject?, widget: JSONObject): ByteArray? =
        picture(c, feed, widget)?.let { picture -> ByteArrayOutputStream().also { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray() }
    private fun pin(c: Context, id: String): Boolean {
        val manager = AppWidgetManager.getInstance(c)
        if (Build.VERSION.SDK_INT < 26 || manager?.isRequestPinAppWidgetSupported != true) return false
        val done = Intent(c, HomeWidget::class.java).setAction(HomeWidget.PINNED).setData(Uri.fromParts("modori-widget", id, null))
        // The launcher adds the new widget ID to this explicit, app-private broadcast.
        val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        // The launcher shows the real widget while asking.
        val preview = Bundle().apply {
            putParcelable(AppWidgetManager.EXTRA_APPWIDGET_PREVIEW, HomeWidgetViews(c, feed(c), AppWidgetManager.INVALID_APPWIDGET_ID, id).draw(320f, 170f))
        }
        return manager.requestPinAppWidget(provider(c), preview, PendingIntent.getBroadcast(c, 0, done, PendingIntent.FLAG_UPDATE_CURRENT or mutable))
    }
}

internal fun JSONArray?.objects(): List<JSONObject> = (0 until (this?.length() ?: 0)).mapNotNull { this?.optJSONObject(it) }
internal fun JSONObject.text(key: String): String = if (isNull(key)) "" else optString(key)

class HomeWidget : AppWidgetProvider() {
    companion object {
        const val TAP = "app.modori.WIDGET_TAP"
        const val PINNED = "app.modori.WIDGET_PINNED"
        const val REFRESH = "app.modori.WIDGET_REFRESH"
        const val REDRAW = "app.modori.WIDGET_REDRAW"
    }
    override fun onReceive(c: Context, intent: Intent) {
        when (intent.action) {
            TAP -> HomeWidgets.tap(c, intent.getStringExtra("widget") ?: return, intent.getStringExtra("control") ?: return, intent.getStringExtra("action") ?: return)
            REFRESH -> HomeWidgetJob.refresh(c)
            REDRAW -> HomeWidgets.tick(c)
            PINNED -> {
                val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
                if (id in HomeWidgets.placed(c)) intent.data?.schemeSpecificPart?.let { HomeWidgets.bind(c, id, it) }
            }
            else -> super.onReceive(c, intent)
        }
    }
    override fun onUpdate(c: Context, manager: AppWidgetManager, ids: IntArray) {
        HomeWidgets.draw(c, ids)
        HomeWidgetJob.periodic(c)
        HomeWidgetJob.refresh(c)
    }
    override fun onAppWidgetOptionsChanged(c: Context, manager: AppWidgetManager, id: Int, options: Bundle) = HomeWidgets.draw(c, intArrayOf(id))
    override fun onDeleted(c: Context, ids: IntArray) = HomeWidgets.removed(c, ids)
    override fun onDisabled(c: Context) = HomeWidgets.stop(c)
}

class HomeWidgetJob : JobService() {
    companion object {
        private const val PERIODIC = 17870
        private const val REFRESH = 17871
        private const val RETRY = 17872
        private const val TAPS = 20000
        private fun jobs(c: Context) = c.getSystemService(JobScheduler::class.java)
        private fun job(c: Context, id: Int) = JobInfo.Builder(id, ComponentName(c, HomeWidgetJob::class.java))
        // No network condition: an offline phone must still be able to say so.
        private fun now(c: Context, id: Int, extras: PersistableBundle = PersistableBundle()): Boolean {
            if (Build.VERSION.SDK_INT >= 31 &&
                jobs(c).schedule(job(c, id).setExtras(extras).setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS) return true
            return jobs(c).schedule(job(c, id).setExtras(extras).setOverrideDeadline(0).build()) == JobScheduler.RESULT_SUCCESS
        }
        /** Fifteen minutes is the shortest period Android allows. */
        fun periodic(c: Context) {
            if (jobs(c).allPendingJobs.none { it.id == PERIODIC }) {
                jobs(c).schedule(job(c, PERIODIC).setPeriodic(900_000).setPersisted(true).build())
            }
        }
        fun refresh(c: Context, ask: Boolean = true) = now(c, REFRESH, PersistableBundle().apply { putBoolean("ask", ask) })
        fun retry(c: Context, wait: Long) {
            val extras = PersistableBundle().apply { putBoolean("ask", false) }
            jobs(c).schedule(job(c, RETRY).setExtras(extras).setMinimumLatency(wait).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).build())
        }
        fun tap(c: Context, widget: String, control: String, action: String, at: Long) = now(
            c, TAPS + ("$widget/$control".hashCode() and 0xFFFF),
            PersistableBundle().apply {
                putString("widget", widget); putString("control", control); putString("action", action); putLong("at", at)
            },
        )
        fun cancel(c: Context) = listOf(PERIODIC, REFRESH, RETRY).forEach { jobs(c).cancel(it) }
    }
    override fun onStartJob(params: JobParameters): Boolean {
        thread {
            runCatching {
                val x = params.extras
                when (params.jobId) {
                    PERIODIC, REFRESH, RETRY -> HomeWidgets.refresh(this, x.getBoolean("ask", true))
                    else -> HomeWidgets.perform(this, x.getString("widget")!!, x.getString("control")!!, x.getString("action")!!, x.getLong("at"))
                }
            }
            Handler(mainLooper).post { jobFinished(params, false) }
        }
        return true
    }
    // A repeated tap job could send a command twice. Its deadline already reports the failure.
    override fun onStopJob(params: JobParameters) = false
}

/** Shown by the launcher when a widget is added or changed. */
class HomeWidgetPicker : Activity() {
    private var id = AppWidgetManager.INVALID_APPWIDGET_ID
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        if (AppWidgetManager.getInstance(this)?.getAppWidgetInfo(id)?.provider != ComponentName(this, HomeWidget::class.java)) return finish()
        val view = ListView(this).apply {
            fitsSystemWindows = true
            divider = null
            addHeaderView(layoutInflater.inflate(R.layout.hw_choice_title, this, false), null, false)
        }
        val empty = TextView(this).apply {
            val edge = (24 * resources.displayMetrics.density).toInt()
            setPadding(edge, edge, edge, edge)
            fitsSystemWindows = true
        }
        fun show(online: Boolean?) {
            val widgets = HomeWidgets.list(HomeWidgets.feed(this))
            if (widgets.isEmpty()) {
                empty.text = when (online) {
                    null -> "위젯을 불러오고 있어요."
                    true -> "새 위젯은 채팅에서 만들어 달라고 말해 주세요."
                    false -> "서버에 연결하지 못했어요. 앱의 서버 연결을 확인해 주세요."
                }
                return setContentView(empty)
            }
            if (view.isAttachedToWindow) return
            val feed = HomeWidgets.feed(this)
            view.adapter = object : ArrayAdapter<JSONObject>(this, R.layout.hw_choice, R.id.hw_text, widgets) {
                override fun getView(at: Int, old: View?, parent: ViewGroup) = super.getView(at, old, parent).apply {
                    val widget = widgets[at]
                    findViewById<TextView>(R.id.hw_text).text = widget.optString("title")
                    findViewById<TextView>(R.id.hw_value).text = HomeWidgets.about(widget).ifEmpty { "내용이 바뀌면 바로 갱신돼요" }
                    findViewById<ImageView>(R.id.hw_art).apply {
                        val clear = (widget.optJSONObject("style")?.optInt("background", 100) ?: 100) < 100
                        setBackgroundResource(if (clear) R.drawable.hw_choice_photo else R.drawable.hw_choice_paper)
                        clipToOutline = true
                        setImageBitmap(HomeWidgets.picture(this@HomeWidgetPicker, feed, widget))
                    }
                }
            }
            view.setOnItemClickListener { _, _, row, _ ->
                HomeWidgets.bind(this, id, widgets[row - view.headerViewsCount].optString("id"))
                setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
                finish()
            }
            setContentView(view)
        }
        show(null)
        thread {
            val online = HomeWidgets.refresh(applicationContext, false)
            runOnUiThread { if (!isFinishing) show(online) }
        }
    }
}
