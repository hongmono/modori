package app.modori

import android.app.Activity
import android.graphics.Insets
import android.os.Looper
import android.view.View
import android.view.WindowInsets
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.time.Duration

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class ImeRecoveryTest {
    private val ime = WindowInsets.Type.ime()
    private fun state(visible: Boolean, height: Int) = WindowInsets.Builder()
        .setVisible(ime, visible)
        .setInsets(ime, Insets.of(0, 0, 0, height))
        .setInsets(WindowInsets.Type.statusBars(), Insets.of(0, 42, 0, 0))
        .build()

    @Test fun interruptedHideRepairsOnlyTheStaleInsetEvenWhenDispatchIsConsumed() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val view = object : View(activity) {
            var root = state(true, 708)
            var applied = root
            override fun getRootWindowInsets() = root
            override fun onApplyWindowInsets(insets: WindowInsets): WindowInsets {
                applied = insets
                return insets
            }
        }
        activity.setContentView(view)
        val recovery = ImeRecovery(view)
        view.setOnApplyWindowInsetsListener { _, _ -> WindowInsets.CONSUMED }
        recovery.onGlobalLayout()
        view.root = state(false, 708)
        view.dispatchApplyWindowInsets(view.root)
        recovery.onGlobalLayout()
        assertEquals(708, view.applied.getInsets(ime).bottom)
        fun settle() = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(500))
        settle()
        assertEquals(0, view.applied.getInsets(ime).bottom)
        assertEquals(42, view.applied.getInsets(WindowInsets.Type.statusBars()).top)

        // A quick reopen during resize or drag must win over a pending correction.
        recovery.refresh()
        view.root = state(true, 320)
        view.onApplyWindowInsets(view.root)
        settle()
        assertEquals(320, view.applied.getInsets(ime).bottom)
        view.root = state(false, 0)
        recovery.refresh()
        settle()
        assertEquals(0, view.applied.getInsets(ime).bottom)
        recovery.dispose()
    }
}
