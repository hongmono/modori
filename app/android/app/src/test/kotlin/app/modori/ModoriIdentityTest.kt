package app.modori

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class ModoriIdentityTest {
    @Suppress("DEPRECATION")
    @Test fun newInstallOwnsItsProviderSharesWidgetAndPushService() {
        val app = RuntimeEnvironment.getApplication()
        val pm = app.packageManager
        val id = java.io.File("application-id.txt").readText().trim()
        assertEquals(id, app.packageName)
        val provider = requireNotNull(pm.resolveContentProvider("$id.updates", 0))
        assertEquals(id, provider.packageName)
        assertFalse(provider.exported)
        assertEquals(RemainingWidget::class.java.name,
            pm.getReceiverInfo(ComponentName(app, RemainingWidget::class.java), 0).name)
        assertEquals(HubPush::class.java.name,
            pm.getServiceInfo(ComponentName(app, HubPush::class.java), 0).name)
        for (action in listOf(Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE)) {
            val intent = Intent(action).setType("image/png").setPackage(id)
            assertEquals(MainActivity::class.java.name,
                pm.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.name)
        }
    }
}
