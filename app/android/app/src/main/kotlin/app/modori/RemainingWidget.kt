package app.modori

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.concurrent.thread

class RemainingWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "${context.packageName}.REFRESH_USAGE") {
            val manager = AppWidgetManager.getInstance(context)
            onUpdate(context, manager, manager.getAppWidgetIds(ComponentName(context, RemainingWidget::class.java)))
        } else super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val pending = goAsync()
        thread {
            try { refresh(context, manager, ids) }
            finally { pending?.finish() }
        }
    }

    companion object {
        private val labels = mapOf(
            "claude" to (R.id.claude_name to "Claude"),
            "codex" to (R.id.codex_name to "Codex"),
            "agy" to (R.id.agy_name to "agy"),
        )
        private val fields = mapOf(
            "claude" to (R.id.claude_five to R.id.claude_week),
            "codex" to (R.id.codex_five to R.id.codex_week),
            "agy" to (R.id.agy_five to R.id.agy_week),
        )

        fun refreshIfPlaced(context: Context) {
            val c = context.applicationContext
            val manager = AppWidgetManager.getInstance(c) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(c, RemainingWidget::class.java))
            if (ids.isNotEmpty()) thread { refresh(c, manager, ids) }
        }

        private fun refresh(c: Context, manager: AppWidgetManager, ids: IntArray) {
            val prefs = HubAlerts.prefs(c)
            val base = prefs.getString("base", "").orEmpty()
            val usage = runCatching { HubAlerts.usage(base) }.getOrNull()
            if (base == prefs.getString("base", "")) manager.updateAppWidget(ids, render(c, usage))
        }

        internal fun render(c: Context, usage: JSONObject?): RemoteViews {
            val views = RemoteViews(c.packageName, R.layout.remaining_widget)
            val rows = usage?.optJSONArray("providers")
            val providers = (0 until (rows?.length() ?: 0)).mapNotNull { rows?.optJSONObject(it) }.associateBy { it.optString("id") }
            fun percent(row: JSONObject?, window: String): String {
                val n = row?.optJSONObject(window)?.opt("remaining") as? Number ?: return "알 수 없음"
                return if (n.toInt() in 0..100) "${n.toInt()}%" else "알 수 없음"
            }
            val parser = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
            val clock = SimpleDateFormat("HH:mm", Locale.US).apply { timeZone = TimeZone.getTimeZone("Asia/Seoul") }
            val date = SimpleDateFormat("MM/dd", Locale.US).apply { timeZone = clock.timeZone }
            val prefs = HubAlerts.prefs(c)
            val update = prefs.edit()
            for ((id, pair) in fields) {
                val key = "quota.time.$id"
                val at = providers[id]?.optString("at")?.let { runCatching { parser.parse(it)?.time }.getOrNull() }
                if (at != null) update.putLong(key, at)
                val last = at ?: prefs.getLong(key, 0L)
                if (last > 0) {
                    val stamp = if (date.format(last) == date.format(System.currentTimeMillis())) clock.format(last) else date.format(last)
                    val (label, name) = labels.getValue(id)
                    views.setTextViewText(label, "$name  $stamp")
                }
                val row = providers[id]
                val week = percent(row, "week")
                if (id == "claude") {
                    // Keep this observation under the same server-scoped keys as its timestamp.
                    val saved = "$key.week"
                    if (at != null && week.endsWith("%")) update.putString(saved, week)
                    else if (usage != null) update.remove(saved)
                    val shown = if (usage == null) prefs.getString(saved, week) ?: week else week
                    val stale = usage == null || row?.optBoolean("stale") == true
                    views.setTextViewText(pair.first, if (stale && shown.endsWith("%")) "이전 값" else "")
                    views.setTextViewText(pair.second, shown)
                } else {
                    views.setTextViewText(pair.first, percent(row, "five"))
                    views.setTextViewText(pair.second, week)
                }
            }
            update.apply()
            val intent = Intent(c, RemainingWidget::class.java).setAction("${c.packageName}.REFRESH_USAGE")
            views.setOnClickPendingIntent(R.id.remaining, PendingIntent.getBroadcast(c, 42, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            return views
        }
    }
}
