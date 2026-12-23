package app.modori

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// A vibration that is really weaker or stronger than the phone's own for a key.
// It counts as touch feedback, so the phone's switch for that still turns it off.
class Haptics(context: Context, messenger: BinaryMessenger) {
    private val vibrator = context.getSystemService(Vibrator::class.java)
    private val resolver = context.contentResolver

    init {
        MethodChannel(messenger, "modori/haptics").setMethodCallHandler { call, result ->
            when {
                call.method != "play" -> result.notImplemented()
                vibrator?.hasVibrator() != true -> result.success(null)
                else -> {
                    play(call.argument<Boolean>("strong") == true)
                    result.success(null)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun play(strong: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(effect(strong), VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
            return
        }
        if (Settings.System.getInt(resolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1) == 0) return
        val touch = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) vibrator.vibrate(effect(strong), touch)
        else vibrator.vibrate(if (strong) 30L else 8L, touch)
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.O)
    private fun effect(strong: Boolean) =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            VibrationEffect.createPredefined(if (strong) VibrationEffect.EFFECT_HEAVY_CLICK else VibrationEffect.EFFECT_TICK)
        else VibrationEffect.createOneShot(if (strong) 30L else 8L, if (strong) 255 else 60)
}
