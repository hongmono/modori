package app.modori

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/**
 * Lets a hub wake this phone without the app's Firebase key. The relay seals the push token into a
 * handle, and the hub gets only that handle. The relay never learns the hub, a name or a message.
 * See relay/README.md. An empty push_relay in branding.json turns all of this off.
 */
internal object PushRelay {
    private const val RENEW_MS = 30 * 86_400_000L
    /** One registration or revocation at a time: a late revocation would end a newer handle too. */
    private val network = Any()

    // Tests replace these two.
    internal var address: (Context) -> String = { it.getString(R.string.push_relay) }
    internal var hub: (String, String, JSONObject?) -> JSONObject = HubAlerts::request

    private fun prefs(c: Context) = HubAlerts.prefs(c)
    private fun read(c: Context, key: String) = prefs(c).getString(key, null)?.let { JSONObject(it) }
    fun active(c: Context) = prefs(c).contains("relay")
    fun offered(c: Context, config: JSONObject) = address(c).let { it.isNotEmpty() && it == config.optString("relay") }

    /** Android 13 and later ask for the notification permission. Before that only this question protects the choice. */
    fun mustAsk(c: Context) = Build.VERSION.SDK_INT < 33 && address(c).isNotEmpty() && !prefs(c).getBoolean("relay.allowed", false)

    /** [answer] is called once, also when the question is dismissed. Only a yes is remembered. */
    fun ask(activity: Activity, answer: (Boolean) -> Unit): AlertDialog {
        var yes = false
        val night = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        return AlertDialog.Builder(activity, if (night) android.R.style.Theme_DeviceDefault_Dialog_Alert else android.R.style.Theme_DeviceDefault_Light_Dialog_Alert)
            .setTitle("앱이 꺼져 있을 때도 알려 드릴까요?")
            .setMessage("폰을 깨우려고 이 앱의 알림 번호를 ${Uri.parse(address(activity)).host}과 Google에 등록해요.\n\n메시지 내용, 제목, 이름은 보내지 않아요. 설정에서 언제든 끌 수 있어요.")
            .setPositiveButton("알림 받기") { _, _ -> yes = true }
            .setNegativeButton("받지 않기", null)
            .setOnDismissListener {
                if (yes) prefs(activity).edit().putBoolean("relay.allowed", true).commit()
                answer(yes)
            }
            .show()
    }

    /** Runs on a background thread. Throws when the relay or the hub cannot be reached, and the job tries again. */
    fun register(c: Context, base: String, token: String, now: Long = System.currentTimeMillis()) = synchronized(network) {
        finish(c)
        if (mustAsk(c)) return@synchronized
        val saved = read(c, "relay")?.takeIf {
            it.optString("token") == token && it.optString("url") == address(c) && now - it.optLong("at") in 0 until RENEW_MS
        }
        if (saved == null || !give(c, base, saved)) {
            check(give(c, base, obtain(c, base, token, now) ?: return@synchronized)) { "Handle refused" }
        }
    }

    /** False when the hub knows that this handle has ended. */
    private fun give(c: Context, base: String, handle: JSONObject): Boolean {
        if (!wanted(c, base)) return true
        return !hub(base, "devices", JSONObject().put("device", HubAlerts.device(c)).put("handle", handle.getString("handle")))
            .optBoolean("renew")
    }

    private fun wanted(c: Context, base: String) = prefs(c).getBoolean("enabled", false) && prefs(c).getString("base", "") == base

    private fun obtain(c: Context, base: String, token: String, now: Long): JSONObject? {
        val url = address(c)
        val (status, text) = post("$url/v1/register/android", token)
        if (status != 201 || !Regex("[\\w-]{1,2048}").matches(text)) throw IOException("Relay answered $status")
        val entry = JSONObject().put("handle", text).put("token", token).put("url", url).put("base", base).put("at", now)
        synchronized(this) {
            prefs(c).edit().putString("relay", entry.toString()).commit()
            // Alerts were turned off, or the hub changed, while the relay was answering.
            if (wanted(c, base)) return entry
        }
        end(c)
        return null
    }

    /** Alerts are off or the hub changes. Returns at once. The network part waits for a connection if needed. */
    @Synchronized fun end(c: Context) {
        val prefs = prefs(c)
        prefs.getString("relay", null)?.let { prefs.edit().putString("relay.ended", it).remove("relay").commit() }
        if (prefs.contains("relay.ended")) HubSync.revoke(c)
    }

    /** Ends the handle at the relay, which matters most, then at the hub it was given to. */
    fun finish(c: Context) {
        synchronized(network) {
            val ended = read(c, "relay.ended") ?: return
            val (status, _) = post(ended.getString("url") + "/v1/revoke", ended.getString("handle"))
            // 400 and 410: it had already ended.
            if (status !in listOf(204, 400, 410)) throw IOException("Relay answered $status")
            // An old hub may be gone for good. Its next signal then gets 410, and it stops by itself.
            runCatching { hub(ended.getString("base"), "devices", JSONObject().put("device", HubAlerts.device(c)).put("handle", JSONObject.NULL)) }
            prefs(c).edit().remove("relay.ended").commit()
        }
    }

    /** For the settings screen: "direct" without a relay, "ok", or what is wrong. */
    fun state(c: Context): String {
        val url = address(c)
        if (url.isEmpty()) return "direct"
        if (!prefs(c).getBoolean("enabled", false)) return "off"
        val config = runCatching { hub(prefs(c).getString("base", "")!!, "push", null) }.getOrNull() ?: return "offline"
        if (HubAlerts.own(c, config)) return "direct"
        if (!offered(c, config)) return "unsupported"
        if (!active(c)) return "unregistered"
        val phones = config.optJSONArray("phones") ?: return "unregistered"
        val mine = (0 until phones.length()).map { phones.getJSONObject(it) }.firstOrNull { it.optString("device") == HubAlerts.device(c) }
            ?: return "unregistered"
        return if (mine.isNull("problem")) "ok" else mine.optString("problem")
    }

    private fun post(url: String, body: String): Pair<Int, String> {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "text/plain")
            // Android would name the phone model and the Android version here.
            connection.setRequestProperty("User-Agent", "app")
            connection.outputStream.use { it.write(body.toByteArray()) }
            val status = connection.responseCode
            val text = if (status == 201) connection.inputStream.use { it.readBytes().decodeToString() } else ""
            return status to text
        } finally {
            connection.disconnect()
        }
    }
}
