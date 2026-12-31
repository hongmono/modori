package app.modori

import android.app.*
import android.content.*
import android.os.Build
import java.util.UUID
import android.os.PowerManager
import android.os.Looper
import android.os.Handler
import androidx.core.app.NotificationCompat
import android.app.job.*
import com.google.android.gms.tasks.Tasks
import java.util.concurrent.TimeUnit
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONObject
import kotlin.concurrent.thread

internal object BackgroundCore {
    init { System.loadLibrary("modori_core") }
    external fun request(base: String, path: String, body: String): String
    external fun draw(svg: String, width: Float, height: Float, scale: Float, fonts: Array<ByteArray>): ByteArray
}

// FCM carries only a wake-up. Private previews come from the authenticated hub.
object HubAlerts {
    private const val MESSAGES = "messages"
    private const val UNKNOWN = "unknown"

    fun ensureChannel(c: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            // Reusing the channel ID preserves the owner's sound and importance preferences.
            c.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(MESSAGES, c.getString(R.string.app_name), NotificationManager.IMPORTANCE_HIGH)
            )
        }
    }

    @Volatile var foreground: MainActivity? = null
    private val main = Handler(Looper.getMainLooper())


    private fun onScreen(c: Context) = foreground?.takeIf {
        c.getSystemService(PowerManager::class.java).isInteractive &&
            !c.getSystemService(KeyguardManager::class.java).isKeyguardLocked
    }

    internal fun deliver(c: Context, room: String, id: String, text: String, seq: Long, count: Int, silent: Boolean = false) {
        if (seq > 0 && seq <= prefs(c).getLong("read.$room", 0)) return
        val activity = onScreen(c)
        if (activity != null) {
            main.post { activity.incoming(room) }
        } else {
            val tag = if (seq > 0) "room:$room" else id
            if (seq > 0) prefs(c).edit().putLong("last.$room", seq).apply()
            c.getSystemService(NotificationManager::class.java).notify(tag, 2, notification(c, room, text, count, silent))
        }
    }

    /**
     * The relay woke the phone, but the hub did not answer, for example while Tailscale is off.
     * Android lowers the priority of signals that show nothing. The next batch takes its place.
     */
    internal fun unreachable(c: Context) {
        if (prefs(c).getBoolean("enabled", false) && onScreen(c) == null) {
            c.getSystemService(NotificationManager::class.java).notify(UNKNOWN, 2, notification(c, null, "새 소식이 있어요"))
        }
    }

    // One notification per room. Message seq and the /deliveries cursor are different counters.
    @Synchronized fun readThrough(c: Context, room: String, seq: Long, count: Int, oldIds: List<String> = emptyList()) {
        val prefs = prefs(c)
        val prior = prefs.getLong("read.$room", 0)
        if (seq <= 0 || seq < prior) return
        val manager = c.getSystemService(NotificationManager::class.java)
        // Earlier APKs used the message UUID as the tag.
        if (oldIds.isNotEmpty()) {
            manager.activeNotifications.filter { it.id == 2 && it.tag in oldIds }.forEach { manager.cancel(it.tag, 2) }
        }
        if (seq == prior) return
        prefs.edit().putLong("read.$room", seq).apply()
        val tag = "room:$room"
        if (prefs.getLong("last.$room", 0) <= seq) {
            manager.cancel(tag, 2)
        } else if (count > 0) {
            val posted = manager.activeNotifications.firstOrNull { it.id == 2 && it.tag == tag } ?: return
            val text = posted.notification.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: return
            manager.notify(tag, 2, notification(c, room, text, count, true))
        }
    }

    internal fun applyReads(c: Context, batch: JSONObject): Map<String, Int> {
        val states = batch.optJSONArray("reads") ?: return emptyMap()
        val counts = mutableMapOf<String, Int>()
        for (i in 0 until states.length()) {
            val state = states.getJSONObject(i)
            val room = state.getString("id")
            val count = state.optInt("badgeCount", state.getInt("unreadCount"))
            counts[room] = count
            readThrough(c, room, state.getLong("readSeq"), count)
        }
        // Threads have no place in the badge.
        val threads = batch.optJSONArray("threadReads") ?: return counts
        for (i in 0 until threads.length()) {
            val state = threads.getJSONObject(i)
            readThrough(c, state.getString("id"), state.getLong("readSeq"), 0)
        }
        return counts
    }

    fun prefs(c: Context) = c.getSharedPreferences("hub-alerts", Context.MODE_PRIVATE)
    fun setPreview(c: Context, show: Boolean) {
        val prefs = prefs(c)
        val wasVisible = prefs.getBoolean("preview", true)
        prefs.edit().putBoolean("preview", show).apply()
        if (wasVisible && !show) {
            val manager = c.getSystemService(NotificationManager::class.java)
            manager.activeNotifications.filter { it.id == 2 }.forEach { manager.cancel(it.tag, 2) }
        }
    }

    fun enable(c: Context, on: Boolean) {
        val prefs = prefs(c)
        prefs.edit().putBoolean("enabled", on).apply()
        val manager = c.getSystemService(NotificationManager::class.java)
        manager.cancel(1)
        if (Build.VERSION.SDK_INT >= 26) manager.deleteNotificationChannel("connection-v2")
        if (on) HubSync.schedule(c, register = true)
        else {
            HubSync.cancel(c)
            PushRelay.end(c)
        }
    }

    fun notification(c: Context, room: String?, text: String, count: Int = 0, silent: Boolean = false): Notification {
        ensureChannel(c)
        val intent = Intent(c, MainActivity::class.java).putExtra("room", room)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return NotificationCompat.Builder(c, MESSAGES)
            .setSmallIcon(R.drawable.ic_modori_notification)
            .setColor(c.getColor(R.color.notification_accent))
            .setContentTitle(prefs(c).getString("assistantName", c.getString(R.string.app_name))).setContentText(text)
            .setContentIntent(PendingIntent.getActivity(c, room.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true).setNumber(count).setSilent(silent).setOnlyAlertOnce(silent).build()
    }

    fun usage(base: String): JSONObject = request(base, "usage")

    internal fun request(base: String, path: String, body: JSONObject? = null) =
        JSONObject(BackgroundCore.request(base, path, body?.toString().orEmpty()))

    fun receive(c: Context) {
        val prefs = prefs(c)
        val base = prefs.getString("base", "")!!
        val since = prefs.getLong("cursor", -1)
        val path = if (since < 0) "deliveries" else "deliveries?since=$since&preview=1"
        val batch = request(base, path)
        applyBatch(c, base, batch)
        if (batch.getJSONArray("events").length() == 100) HubSync.schedule(c)
    }

    @Synchronized internal fun applyBatch(c: Context, base: String, batch: JSONObject) {
        val prefs = prefs(c)
        if (base != prefs.getString("base", "") || !prefs.getBoolean("enabled", false)) return
        val previous = prefs.getLong("cursor", -1)
        val counts = applyReads(c, batch)
        val events = batch.getJSONArray("events")
        val manager = c.getSystemService(NotificationManager::class.java)
        // The phone already rang for these without knowing what they were.
        val rang = manager.activeNotifications.any { it.id == 2 && it.tag == UNKNOWN }
        manager.cancel(UNKNOWN, 2)
        // A delayed batch needs only one alert per room, showing the newest text.
        val rooms = mutableSetOf<String>()
        for (i in events.length()-1 downTo 0) {
            val event = events.getJSONObject(i)
            if (event.getLong("seq") <= previous) break
            // Said in a voice call, where the owner heard it.
            if (event.optBoolean("quiet")) continue
            val room = event.getString("channelId")
            if (!rooms.add(room)) continue
            val fallback = if (event.optBoolean("question")) "답변이 필요한 질문이 있어요." else "새 메시지가 왔어요."
            val text = if (prefs.getBoolean("preview", true)) event.optString("preview").ifBlank { fallback } else fallback
            deliver(c, room, event.getString("messageId"), text, event.optLong("messageSeq"), counts[room] ?: 1, rang)
        }
        prefs.edit().putLong("cursor", maxOf(previous, batch.getLong("cursor"))).commit()
    }

    private fun firebase(c: Context) = FirebaseApp.getApps(c).firstOrNull { it.name == FirebaseApp.DEFAULT_APP_NAME }
    /** The hub pushes with this app's own Firebase project, so this app needs no relay. */
    internal fun own(c: Context, config: JSONObject) =
        firebase(c)?.options?.projectId.let { !it.isNullOrEmpty() && it == config.optString("projectId") }

    fun register(c: Context) {
        val base = prefs(c).getString("base", "")!!
        val config = request(base, "push")
        if (!config.optBoolean("enabled")) return
        if (firebase(c) == null) return
        val own = own(c, config)
        if (!own && !PushRelay.offered(c, config)) return
        val token = Tasks.await(FirebaseMessaging.getInstance().token, 12, TimeUnit.SECONDS)
        if (own) registerToken(c, base, token) else PushRelay.register(c, base, token)
    }

    @Synchronized internal fun device(c: Context): String = prefs(c).getString("device", null)
        ?: UUID.randomUUID().toString().also { prefs(c).edit().putString("device", it).apply() }

    fun registerToken(c: Context, base: String, token: String) {
        if (prefs(c).getBoolean("enabled", false) && prefs(c).getString("base", "") == base) {
            request(base, "devices", JSONObject().put("token", token).put("device", device(c)))
        }
    }
}

// One bounded fetch per wake. Android holds the job's wake lock and retries
// failed requests after connectivity returns, even if the activity is gone.
class HubSync : JobService() {
    companion object {
        private const val REGISTER = 17862
        private const val FETCH = 17863
        private const val REVOKE = 17864
        fun cancel(c: Context) {
            c.getSystemService(JobScheduler::class.java).apply { cancel(REGISTER); cancel(FETCH) }
        }
        private fun job(c: Context, id: Int) = JobInfo.Builder(id, ComponentName(c, HubSync::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setBackoffCriteria(10000, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
        /** Runs with alerts off too, until the relay has forgotten this phone. */
        fun revoke(c: Context) {
            c.getSystemService(JobScheduler::class.java).schedule(job(c, REVOKE).build())
        }
        fun schedule(c: Context, register: Boolean = false, urgent: Boolean = false) {
            val jobs = c.getSystemService(JobScheduler::class.java)
            val builder = job(c, if (register) REGISTER else FETCH)
            if (urgent && Build.VERSION.SDK_INT >= 31) {
                if (jobs.schedule(builder.setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS) return
                builder.setExpedited(false)
            }
            jobs.schedule(builder.build())
        }
    }

    private val running = mutableMapOf<Int, JobParameters>()
    private fun wanted(params: JobParameters) = params.jobId == REVOKE || HubAlerts.prefs(this).getBoolean("enabled", false)
    override fun onStartJob(params: JobParameters): Boolean {
        running[params.jobId] = params
        thread {
            val failed = runCatching {
                if (params.jobId == REVOKE) {
                    PushRelay.finish(this)
                } else if (wanted(params)) {
                    HubAlerts.receive(this)
                    if (params.jobId == REGISTER) HubAlerts.register(this)
                }
            }.isFailure
            Handler(mainLooper).post {
                if (running[params.jobId] === params) {
                    running.remove(params.jobId)
                    jobFinished(params, failed && wanted(params))
                }
            }
        }
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean {
        running.remove(params.jobId)
        return wanted(params)
    }
}

class HubBoot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (HubAlerts.prefs(context).getBoolean("enabled", false)) HubAlerts.enable(context, true)
        else PushRelay.end(context)
    }
}

class HubPush : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        if (HubAlerts.prefs(this).getBoolean("enabled", false)) HubSync.schedule(this, register = true)
    }
    override fun onDeletedMessages() {
        if (HubAlerts.prefs(this).getBoolean("enabled", false)) HubSync.schedule(this)
    }
    override fun onMessageReceived(message: RemoteMessage) {
        if (message.data["syncWidgets"] == "1") return HomeWidgets.pushed(this)
        if (!HubAlerts.prefs(this).getBoolean("enabled", false)) return
        if (message.data["syncReads"] != "1" && !message.data.containsKey("messageId")) return
        // Firebase runs this callback off the main thread with a short wake lock.
        // Try immediately during the high-priority Doze exemption, then retry as a job.
        if (runCatching { HubAlerts.receive(this) }.isFailure) {
            if (message.data.containsKey("messageId") && PushRelay.active(this)) HubAlerts.unreachable(this)
            HubSync.schedule(this, urgent = message.priority == RemoteMessage.PRIORITY_HIGH)
        }
    }
}
