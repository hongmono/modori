package app.modori

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** The phone's part of a voice call: the permissions, and the service that keeps it going with the screen off. */
internal class Calls(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "modori/call")
    private var asking: MethodChannel.Result? = null
    private val screen = activity.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "modori:call").apply { setReferenceCounted(false) }

    init {
        current = this
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "prepare" -> prepare(result)
                // Only a Mac has devices that keep the app waiting.
                "devices" -> result.success(true)
                "start" -> {
                    PhoneControl.calling = true
                    CallService.start(activity, call.argument<String>("name")!!)
                    result.success(null)
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                // At the ear the screen goes dark, so that a cheek presses nothing.
                "ear" -> {
                    ear = call.arguments == true
                    dark()
                    result.success(null)
                }
                "assisted" -> {
                    if (assisted) locked = keyguard()
                    result.success(assisted)
                    assisted = false
                }
                // Over the lock there is only the call, and only one that the assistant button began.
                "shown" -> {
                    overLock(call.arguments == true)
                    result.success(null)
                }
                "settings" -> {
                    activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun granted(name: String) = activity.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED

    /** Only the microphone is needed. Once it is there, a headset and the notification are asked for one time. */
    private fun prepare(result: MethodChannel.Result) {
        if (asking != null) return result.success(false)
        asking = result
        if (granted(Manifest.permission.RECORD_AUDIO)) askMore()
        else activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), CODE)
    }

    private fun askMore() {
        val prefs = activity.getSharedPreferences("call", Context.MODE_PRIVATE)
        val more = listOfNotNull(
            Manifest.permission.BLUETOOTH_CONNECT.takeIf { Build.VERSION.SDK_INT >= 31 },
            Manifest.permission.POST_NOTIFICATIONS.takeIf { Build.VERSION.SDK_INT >= 33 },
        ).filterNot(::granted)
        if (more.isEmpty() || prefs.getBoolean("asked", false)) return answer()
        prefs.edit().putBoolean("asked", true).apply()
        activity.requestPermissions(more.toTypedArray(), MORE)
    }

    fun onPermission(code: Int) {
        if (code == CODE && granted(Manifest.permission.RECORD_AUDIO)) askMore()
        else if (code == CODE || code == MORE) answer()
    }

    private fun answer() {
        asking?.success(granted(Manifest.permission.RECORD_AUDIO))
        asking = null
    }

    fun tell(method: String) = channel.invokeMethod(method, null)

    private var ear = false
    private var operating = false
    private fun dark() = if (ear && !operating) screen.acquire(3 * 60 * 60 * 1000L) else screen.release()

    /** While the phone is operated its screen stays on, also at the ear. */
    fun operating(on: Boolean) {
        operating = on
        dark()
    }

    /** Back to the call, from the app that was operated. */
    fun front() = activity.startActivity(Intent(activity, MainActivity::class.java).putExtra("call", true).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

    private var locked = false
    private fun assist() {
        locked = keyguard()
        tell("assist")
    }

    private fun keyguard() = activity.getSystemService(KeyguardManager::class.java).isKeyguardLocked

    private fun overLock(shown: Boolean) {
        if (Build.VERSION.SDK_INT < 27) return
        activity.setShowWhenLocked(shown && locked)
        activity.setTurnScreenOn(shown && locked)
    }

    private fun stop() {
        PhoneControl.calling = false
        ear = false
        screen.release()
        overLock(false)
        locked = false
        activity.stopService(Intent(activity, CallService::class.java))
    }

    /** The app's engine ends with its activity, and the call with it. */
    fun close() {
        if (current === this) current = null
        stop()
    }

    companion object {
        private const val CODE = 17865
        private const val MORE = 17867
        var current: Calls? = null
            private set
        private var assisted = false

        /** The assistant button was pressed. An app that is just starting asks for it with "assisted". */
        fun assist() {
            val calls = current
            if (calls == null) assisted = true else calls.assist()
        }
    }
}

class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == HANG_UP) {
            Calls.current?.tell("hangUp")
            stopSelf()
            return START_NOT_STICKY
        }
        val type = if (Build.VERSION.SDK_INT >= 30) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0
        ServiceCompat.startForeground(this, ID, notification(this, intent?.getStringExtra("name").orEmpty()), type)
        return START_NOT_STICKY
    }

    companion object {
        private const val ID = 17866
        private const val CHANNEL = "call"
        const val HANG_UP = "app.modori.HANG_UP"

        fun start(c: Context, name: String) =
            ContextCompat.startForegroundService(c, Intent(c, CallService::class.java).putExtra("name", name))

        internal fun notification(c: Context, name: String) = run {
            if (Build.VERSION.SDK_INT >= 26) {
                c.getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel(CHANNEL, c.getString(R.string.call_channel), NotificationManager.IMPORTANCE_LOW)
                )
            }
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            val open = PendingIntent.getActivity(c, ID, Intent(c, MainActivity::class.java).putExtra("call", true), flags)
            val hangUp = PendingIntent.getService(c, ID, Intent(c, CallService::class.java).setAction(HANG_UP), flags)
            NotificationCompat.Builder(c, CHANNEL)
                .setSmallIcon(R.drawable.ic_modori_notification)
                .setContentTitle(name)
                .setContentText(c.getString(R.string.call_ongoing))
                .setStyle(NotificationCompat.CallStyle.forOngoingCall(Person.Builder().setName(name.ifBlank { c.getString(R.string.app_name) }).build(), hangUp))
                .setCategory(NotificationCompat.CATEGORY_CALL)
                .setContentIntent(open)
                .setWhen(System.currentTimeMillis())
                .setUsesChronometer(true)
                .setOngoing(true)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .build()
        }
    }
}
