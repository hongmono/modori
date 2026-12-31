package app.modori

import android.app.NotificationManager
import android.content.Context
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class HubAlertsTest {
    @Test fun hiddenPreviewStillAdvancesDeliveryCursor() {
        val c: Context = RuntimeEnvironment.getApplication()
        val manager = c.getSystemService(NotificationManager::class.java)
        val prefs = HubAlerts.prefs(c)
        prefs.edit().clear().putString("base", "hub").putBoolean("enabled", true).commit()
        HubAlerts.setPreview(c, false)
        val batch = JSONObject("""{"cursor":2,"events":[
            {"seq":2,"channelId":"chat","messageId":"q1","messageSeq":7,"preview":"private message"}
        ]}""")
        HubAlerts.applyBatch(c, "hub", batch)
        val alert = manager.activeNotifications.single().notification
        assertEquals("새 메시지가 왔어요.", alert.extras.getString(android.app.Notification.EXTRA_TEXT))
        assertEquals(2L, prefs.getLong("cursor", -1))
    }

    @Test fun whatWasSaidInACallIsNotToldAgain() {
        val c: Context = RuntimeEnvironment.getApplication()
        val manager = c.getSystemService(NotificationManager::class.java)
        val prefs = HubAlerts.prefs(c)
        prefs.edit().clear().putString("base", "hub").putBoolean("enabled", true).putLong("cursor", 1).commit()
        val said = """{"seq":%d,"channelId":"chat","messageId":"c%d","messageSeq":%d,"preview":"통화에서 한 말","quiet":true}"""
        HubAlerts.applyBatch(c, "hub", JSONObject("""{"cursor":2,"events":[${said.format(2, 2, 2)}]}"""))
        assertEquals(0, manager.activeNotifications.size)
        assertEquals(2L, prefs.getLong("cursor", -1))
        val late = """{"seq":3,"channelId":"chat","messageId":"m3","messageSeq":3,"preview":"맡긴 일의 결과"}"""
        HubAlerts.applyBatch(c, "hub", JSONObject("""{"cursor":4,"events":[$late,${said.format(4, 4, 4)}]}"""))
        val alert = manager.activeNotifications.single().notification
        assertEquals("맡긴 일의 결과", alert.extras.getString(android.app.Notification.EXTRA_TEXT))
    }

    @Test fun noOngoingServiceAndOnlyAuthenticatedPrivatePreviewSurvives() {
        val c: Context = RuntimeEnvironment.getApplication()
        val manager = c.getSystemService(NotificationManager::class.java)
        HubAlerts.prefs(c).edit().clear().putString("base", "hub").putLong("cursor", 1).commit()
        HubAlerts.enable(c, true)
        assertEquals(0, manager.activeNotifications.size)
        assertEquals(null, org.robolectric.Shadows.shadowOf(RuntimeEnvironment.getApplication()).nextStartedService)
        val power = c.getSystemService(android.os.PowerManager::class.java)
        org.robolectric.Shadows.shadowOf(power).apply {
            setIsInteractive(false)
            setIsDeviceIdleMode(true)
        }
        assertEquals(true, power.isDeviceIdleMode)
        val batch = JSONObject("""{"cursor":3,"events":[
            {"seq":2,"channelId":"chat","messageId":"q1","messageSeq":7,"preview":"earlier"},
            {"seq":3,"channelId":"chat","messageId":"q2","messageSeq":8,"preview":"사진 3장"}
        ]}""")
        HubAlerts.applyBatch(c, "wrong", batch)
        assertEquals(0, manager.activeNotifications.size)
        HubAlerts.applyBatch(c, "hub", batch)
        val alert = manager.activeNotifications.single().notification
        assertEquals("사진 3장", alert.extras.getString(android.app.Notification.EXTRA_TEXT))
        assertEquals(android.app.Notification.VISIBILITY_PRIVATE, alert.visibility)
        assertEquals(0, alert.flags and android.app.Notification.FLAG_ONGOING_EVENT)
        manager.cancelAll()
        HubAlerts.applyBatch(c, "hub", batch)
        assertEquals(0, manager.activeNotifications.size)
        HubSync.schedule(c, urgent = true)
        assertEquals(true, c.getSystemService(android.app.job.JobScheduler::class.java).allPendingJobs.any { it.isExpedited })
        HubAlerts.enable(c, false)
    }

    @Test fun threadBadgesCountPostsAndSyncClearsOnlyReadRooms() {
        val context: Context = RuntimeEnvironment.getApplication()
        val manager = context.getSystemService(NotificationManager::class.java)
        val counts = HubAlerts.applyReads(context, JSONObject("""{"reads":[
            {"id":"thread","readSeq":0,"unreadCount":3,"badgeCount":1},
            {"id":"alerts","readSeq":0,"unreadCount":2}
        ]}"""))
        HubAlerts.deliver(context, "thread", "q1", "question", 7, counts.getValue("thread"))
        HubAlerts.deliver(context, "alerts", "q2", "question", 8, counts.getValue("alerts"))
        fun posted() = manager.activeNotifications.associate { it.tag to it.notification.number }
        assertEquals(mapOf("room:thread" to 1, "room:alerts" to 2), posted())
        HubAlerts.applyReads(context, JSONObject("""{"reads":[
            {"id":"thread","readSeq":7,"unreadCount":0,"badgeCount":0}
        ]}"""))
        HubAlerts.deliver(context, "thread", "q1", "late", 7, 1)
        assertEquals(mapOf("room:alerts" to 2), posted())
        HubAlerts.readThrough(context, "alerts", 8, 0)
        assertEquals(0, posted().size)
    }

    @Test fun aThreadThatWasReadClearsItsAlertAndRingsNoMore() {
        val context: Context = RuntimeEnvironment.getApplication()
        val manager = context.getSystemService(NotificationManager::class.java)
        fun posted() = manager.activeNotifications.map { it.tag }
        fun read(seq: Int) = HubAlerts.applyReads(context, JSONObject("""{"reads":[],"threadReads":[{"id":"work-1","readSeq":$seq}]}"""))
        HubAlerts.deliver(context, "work-1", "q1", "question", 7, 1)
        assertEquals(0, read(6).size)
        assertEquals(listOf("room:work-1"), posted())
        read(7)
        HubAlerts.deliver(context, "work-1", "q1", "late", 7, 1)
        assertEquals(emptyList<String>(), posted())
    }

    @Test fun onlyReadNotificationsDisappear() {
        val context: Context = RuntimeEnvironment.getApplication()
        val manager = context.getSystemService(NotificationManager::class.java)
        fun posted() = manager.activeNotifications.associate { it.tag to it.notification.number }
        HubAlerts.deliver(context, "chat", "m1", "message", 1, 1)
        HubAlerts.deliver(context, "design", "m2", "question", 2, 1)
        HubAlerts.deliver(context, "chat", "m3", "newer message", 3, 2)
        assertEquals(mapOf("room:chat" to 2, "room:design" to 1), posted())
        HubAlerts.readThrough(context, "chat", 1, 1)
        assertEquals(mapOf("room:chat" to 1, "room:design" to 1), posted())
        HubAlerts.readThrough(context, "chat", 3, 0)
        HubAlerts.readThrough(context, "chat", 1, 1)
        HubAlerts.deliver(context, "chat", "m3", "late", 3, 1)
        assertEquals(mapOf("room:design" to 1), posted())
        manager.notify("old-id", 2, HubAlerts.notification(context, "design", "old"))
        HubAlerts.readThrough(context, "design", 2, 0, listOf("old-id"))
        assertEquals(0, posted().size)
    }
}
