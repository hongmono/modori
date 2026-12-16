package app.modori

import android.graphics.Insets
import android.os.Build
import android.view.View
import android.view.ViewTreeObserver
import android.view.WindowInsets

// Flutter defers IME insets until WindowInsetsAnimation.onEnd. If Android
// interrupts that animation, requestApplyInsets alone can be consumed again.
internal class ImeRecovery(private val view: View) : ViewTreeObserver.OnGlobalLayoutListener {
    private var covered: Boolean? = null
    private val settle = Runnable {
        if (Build.VERSION.SDK_INT < 30 || !view.isAttachedToWindow) return@Runnable
        val root = view.rootWindowInsets ?: return@Runnable
        val ime = WindowInsets.Type.ime()
        // Re-read at execution time. Never dismiss or resize a newly opened keyboard.
        if (!root.isVisible(ime) || root.getInsets(ime).bottom == 0) {
            // Bypass the deferring listener, just as Flutter does on animation frames.
            view.onApplyWindowInsets(WindowInsets.Builder(root).setInsets(ime, Insets.NONE).build())
        }
    }

    init {
        if (Build.VERSION.SDK_INT >= 30) view.viewTreeObserver.addOnGlobalLayoutListener(this)
    }

    override fun onGlobalLayout() {
        if (Build.VERSION.SDK_INT < 30) return
        val root = view.rootWindowInsets ?: return
        val ime = WindowInsets.Type.ime()
        val up = root.isVisible(ime) && root.getInsets(ime).bottom > 0
        if (up == covered) return
        covered = up
        view.removeCallbacks(settle)
        if (!up) view.postDelayed(settle, 400)
    }

    fun refresh() {
        view.requestApplyInsets()
        if (Build.VERSION.SDK_INT >= 30) {
            view.removeCallbacks(settle)
            view.postDelayed(settle, 400)
        }
    }

    fun dispose() {
        view.removeCallbacks(settle)
        view.viewTreeObserver.removeOnGlobalLayoutListener(this)
    }
}
