package app.modori

import android.app.Activity
import android.app.AlertDialog
import android.app.Notification
import android.app.NotificationManager
import android.app.job.JobScheduler
import android.content.Context
import android.os.Looper
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class PushRelayTest {
    private val c: Context = RuntimeEnvironment.getApplication()
    private val realAddress = PushRelay.address
    private val realHub = PushRelay.hub
    private val server = ServerSocket(0, 10, InetAddress.getLoopbackAddress())
    private val url = "http://127.0.0.1:${server.localPort}"

    /** Everything the relay received, as "path body". */
    private val relayed = mutableListOf<String>()
    private val headers = mutableListOf<String>()
    private var answer: (String) -> Pair<Int, String> = { path -> if (path == "/v1/revoke") 204 to "" else 201 to "handle-${relayed.size}" }

    /** Everything the hub received, as "hub body". */
    private val told = mutableListOf<String>()
    private var hubAnswer: (String, JSONObject?) -> JSONObject = { _, _ -> JSONObject() }

    @Before fun start() {
        HubAlerts.prefs(c).edit().clear().putString("base", "hub").putBoolean("enabled", true).putString("device", "phone").commit()
        PushRelay.address = { url }
        PushRelay.hub = { base, _, body -> body?.let { told += "$base ${it.opt("handle")}" }; hubAnswer(base, body) }
        thread(isDaemon = true) {
            while (!server.isClosed) runCatching {
                server.accept().use { socket ->
                    val input = socket.getInputStream()
                    fun line() = buildString { while (true) { val b = input.read(); if (b < 0 || b == '\n'.code) break; if (b != '\r'.code) append(b.toChar()) } }
                    val path = line().split(" ")[1]
                    var length = 0
                    while (true) {
                        val header = line().ifEmpty { null } ?: break
                        headers += header
                        if (header.startsWith("Content-Length:", true)) length = header.substringAfter(":").trim().toInt()
                    }
                    val body = ByteArray(length).also { java.io.DataInputStream(input).readFully(it) }.decodeToString()
                    relayed += "$path $body"
                    val (status, text) = answer(path)
                    val size = if (status == 204) "" else "Content-Length: ${text.length}\r\n"
                    socket.getOutputStream().write("HTTP/1.1 $status x\r\n${size}Connection: close\r\n\r\n$text".toByteArray())
                }
            }
        }
    }

    @After fun stop() {
        server.close()
        PushRelay.address = realAddress
        PushRelay.hub = realHub
    }

    private fun jobs() = c.getSystemService(JobScheduler::class.java).allPendingJobs.map { it.id }

    @Test fun onlyTheTokenGoesToTheRelayAndOnlyTheHandleToTheHub() {
        PushRelay.register(c, "hub", "token")
        assertEquals(listOf("/v1/register/android token"), relayed)
        assertEquals(listOf("hub handle-1"), told)
        assertTrue(headers.contains("User-Agent: app"))
        assertTrue(PushRelay.active(c))
    }

    @Test fun aHandleIsKeptUntilItIsOldOrThePhoneChanges() {
        PushRelay.register(c, "hub", "token", now = 1000)
        PushRelay.register(c, "hub", "token", now = 2000)
        assertEquals(1, relayed.size)
        assertEquals(listOf("hub handle-1", "hub handle-1"), told)
        PushRelay.register(c, "hub", "token", now = 1000 + 30 * 86_400_000L)
        PushRelay.register(c, "hub", "new-token", now = 2000 + 30 * 86_400_000L)
        assertEquals(listOf("token", "token", "new-token"), relayed.map { it.substringAfter(" ") })
        assertEquals("hub handle-3", told.last())
    }

    @Test fun aHandleTheRelayEndedIsReplaced() {
        PushRelay.register(c, "hub", "token")
        hubAnswer = { _, body -> JSONObject().put("renew", body?.opt("handle") == "handle-1") }
        PushRelay.register(c, "hub", "token")
        assertEquals("hub handle-2", told.last())
        hubAnswer = { _, _ -> JSONObject().put("renew", true) }
        assertTrue(runCatching { PushRelay.register(c, "hub", "token") }.isFailure)
    }

    @Test fun turningAlertsOffEndsTheRegistration() {
        PushRelay.register(c, "hub", "token")
        HubAlerts.enable(c, false)
        assertFalse(PushRelay.active(c))
        assertTrue(17864 in jobs())
        PushRelay.finish(c)
        assertEquals("/v1/revoke handle-1", relayed.last())
        assertEquals("hub null", told.last())
        val before = relayed.size
        PushRelay.finish(c)
        assertEquals(before, relayed.size)
    }

    @Test fun anEndedRegistrationWaitsForTheRelayAndComesBeforeANewOne() {
        PushRelay.register(c, "hub", "token")
        answer = { 503 to "" }
        PushRelay.end(c)
        assertTrue(runCatching { PushRelay.finish(c) }.exceptionOrNull() is IOException)
        // A revocation that arrived later would end the new handle too.
        HubAlerts.prefs(c).edit().putString("base", "hub2").commit()
        assertTrue(runCatching { PushRelay.register(c, "hub2", "token") }.isFailure)
        assertFalse(relayed.drop(1).any { it.startsWith("/v1/register") })
        answer = { path -> if (path == "/v1/revoke") 410 to "" else 201 to "fresh" }
        PushRelay.register(c, "hub2", "token")
        assertEquals(listOf("/v1/revoke handle-1", "/v1/register/android token"), relayed.takeLast(2))
        assertEquals(listOf("hub null", "hub2 fresh"), told.takeLast(2))
    }

    @Test fun aHubThatIsGoneDoesNotKeepTheRegistration() {
        PushRelay.register(c, "hub", "token")
        hubAnswer = { _, _ -> throw IOException("gone") }
        PushRelay.end(c)
        PushRelay.finish(c)
        assertFalse(HubAlerts.prefs(c).contains("relay.ended"))
    }

    @Test fun alertsTurnedOffWhileRegisteringLeaveNothingBehind() {
        answer = { path ->
            if (path == "/v1/revoke") 204 to "" else {
                HubAlerts.prefs(c).edit().putBoolean("enabled", false).commit()
                201 to "late"
            }
        }
        PushRelay.register(c, "hub", "token")
        assertFalse(PushRelay.active(c))
        assertTrue(told.isEmpty())
        PushRelay.finish(c)
        assertEquals("/v1/revoke late", relayed.last())
    }

    @Test fun aRelayThatFailsIsNotARegistration() {
        for (bad in listOf(429 to "", 302 to "", 500 to "", 201 to "not a handle")) {
            answer = { bad }
            assertTrue("$bad", runCatching { PushRelay.register(c, "hub", "token") }.exceptionOrNull() is IOException)
        }
        assertFalse(PushRelay.active(c))
        assertTrue(told.isEmpty())
    }

    @Test fun settingsSeeWhatTheHubKnows() {
        fun config(relay: String, phones: String = "[]") = JSONObject("""{"enabled":true,"projectId":"","relay":"$relay","phones":$phones}""")
        hubAnswer = { _, _ -> config("https://other.example") }
        assertEquals("unsupported", PushRelay.state(c))
        hubAnswer = { _, _ -> config(url) }
        assertEquals("unregistered", PushRelay.state(c))
        PushRelay.register(c, "hub", "token")
        assertEquals("unregistered", PushRelay.state(c))
        hubAnswer = { _, _ -> config(url, """[{"device":"else","problem":"expired"},{"device":"phone","problem":null}]""") }
        assertEquals("ok", PushRelay.state(c))
        hubAnswer = { _, _ -> config(url, """[{"device":"phone","problem":"limit"}]""") }
        assertEquals("limit", PushRelay.state(c))
        hubAnswer = { _, _ -> throw IOException() }
        assertEquals("offline", PushRelay.state(c))
        HubAlerts.prefs(c).edit().putBoolean("enabled", false).commit()
        assertEquals("off", PushRelay.state(c))
        PushRelay.address = { "" }
        assertEquals("direct", PushRelay.state(c))
    }

    @Test @Config(sdk = [32]) fun androidWithoutAPermissionQuestionIsAskedFirst() {
        PushRelay.register(c, "hub", "token")
        assertTrue("nothing leaves the phone before the answer", relayed.isEmpty() && told.isEmpty())
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val answers = mutableListOf<Boolean>()
        fun ask(act: (AlertDialog) -> Unit) {
            act(PushRelay.ask(activity) { answers += it })
            shadowOf(Looper.getMainLooper()).idle()
        }
        ask { it.cancel() }
        ask { it.getButton(AlertDialog.BUTTON_NEGATIVE).performClick() }
        assertEquals(listOf(false, false), answers)
        PushRelay.register(c, "hub", "token")
        assertTrue(relayed.isEmpty())
        ask { it.getButton(AlertDialog.BUTTON_POSITIVE).performClick() }
        assertEquals(listOf(false, false, true), answers)
        assertFalse(PushRelay.mustAsk(c))
        PushRelay.register(c, "hub", "token")
        assertEquals(1, relayed.size)
    }

    @Test @Config(sdk = [32]) fun withoutARelayOldAndroidIsNotAsked() {
        PushRelay.address = { "" }
        assertFalse(PushRelay.mustAsk(c))
    }

    @Test fun androidWithItsOwnPermissionQuestionIsNotAskedTwice() = assertFalse(PushRelay.mustAsk(c))

    @Test fun aBuildWithoutARelayNeverOffersIt() {
        PushRelay.address = { "" }
        assertFalse(PushRelay.offered(c, JSONObject("""{"relay":""}""")))
        assertFalse(PushRelay.offered(c, JSONObject("{}")))
        HubAlerts.enable(c, false)
        assertFalse(17864 in jobs())
    }

    @Test fun anUnreachableHubStillRingsOnceWithoutDetails() {
        val manager = c.getSystemService(NotificationManager::class.java)
        HubAlerts.unreachable(c)
        HubAlerts.unreachable(c)
        val generic = manager.activeNotifications.single().notification
        assertEquals("새 소식이 있어요", generic.extras.getString(Notification.EXTRA_TEXT))
        HubAlerts.applyBatch(c, "hub", JSONObject("""{"cursor":2,"events":[
            {"seq":2,"channelId":"chat","messageId":"q1","messageSeq":7,"preview":"hello"}
        ]}"""))
        val real = manager.activeNotifications.single().notification
        assertEquals("hello", real.extras.getString(Notification.EXTRA_TEXT))
        assertTrue("the phone already rang", real.silent())
        manager.cancelAll()
        HubAlerts.applyBatch(c, "hub", JSONObject("""{"cursor":3,"events":[
            {"seq":3,"channelId":"chat","messageId":"q2","messageSeq":8,"preview":"next"}
        ]}"""))
        assertFalse(manager.activeNotifications.single().notification.silent())
        manager.cancelAll()
        HubAlerts.prefs(c).edit().putBoolean("enabled", false).commit()
        HubAlerts.unreachable(c)
        assertEquals(0, manager.activeNotifications.size)
    }

    private fun Notification.silent() = group == "silent" || (sound == null && vibrate == null && groupAlertBehavior != Notification.GROUP_ALERT_ALL)
}
