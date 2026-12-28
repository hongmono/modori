package app.modori

import android.content.ClipData
import android.content.Intent
import android.webkit.MimeTypeMap
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.KeyEvent
import android.view.View
import android.widget.FrameLayout
import android.view.inputmethod.InputMethodManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// The in-app updater's native half: this build's version code, a cache folder for the download, and
// Android's own install screen for the checked APK. Installing always waits for the owner's tap there.
class MainActivity : FlutterActivity() {
    private lateinit var shares: IncomingShares
    private var restored = false
    private var ime: ImeRecovery? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        restored = savedInstanceState != null
        super.onCreate(savedInstanceState)
        HubAlerts.ensureChannel(this)
        val view = findViewById<android.view.View>(FLUTTER_VIEW_ID)
        ime = ImeRecovery(view)
        flutterEngine?.let {
            view.setOnDragListener(ChatDrops(this, it.dartExecutor.binaryMessenger) { ime?.refresh() })
        }
    }

    override fun setContentView(view: View) {
        // A Korean IME can consume Enter to finish preedit before Activity sees
        // it. Route only hardware Enter in the focused composer through Flutter
        // once, keeping its normal modifier handling and the software IME path.
        val host = object : FrameLayout(this) {
            override fun dispatchKeyEventPreIme(event: KeyEvent): Boolean {
                if (composer?.editorId != null && event.flags and KeyEvent.FLAG_SOFT_KEYBOARD == 0 &&
                    (event.keyCode == KeyEvent.KEYCODE_ENTER || event.keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER)) {
                    return this@MainActivity.dispatchKeyEvent(event)
                }
                return super.dispatchKeyEventPreIme(event)
            }
        }
        host.addView(view)
        super.setContentView(host)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        // Leave the input connection (including Korean preedit) attached to Flutter.
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 &&
            event.flags and KeyEvent.FLAG_SOFT_KEYBOARD == 0 && event.device?.isPhysicalKeyboard == true &&
            (event.isPrintingKey || event.keyCode == KeyEvent.KEYCODE_DEL || event.keyCode == KeyEvent.KEYCODE_ENTER)) {
            val view = currentFocus
            if (view != null && androidx.core.view.ViewCompat.getRootWindowInsets(view)
                    ?.isVisible(androidx.core.view.WindowInsetsCompat.Type.ime()) == true) {
                getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(view.windowToken, 0)
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onDestroy() {
        microphone?.close()
        calls?.close()
        ime?.dispose()
        ime = null
        super.onDestroy()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) ime?.refresh()
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        HubAlerts.ensureChannel(this)
        window.decorView.post { ime?.refresh() }
    }

    private var composer: ComposerBridge? = null
    private var microphone: Microphone? = null
    private var calls: Calls? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (composer?.onResult(requestCode, resultCode, data) != true) super.onActivityResult(requestCode, resultCode, data)
    }

    private var reply: MethodChannel.Result? = null
    private lateinit var alerts: MethodChannel

    override fun onResume() {
        super.onResume()
        ime?.refresh()
        HubAlerts.foreground = this
    }

    override fun onPause() {
        if (HubAlerts.foreground === this) HubAlerts.foreground = null
        super.onPause()
    }

    fun incoming(room: String) {
        alerts.invokeMethod("foregroundMessage", room)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("call", false)) return calls?.tell("open") ?: Unit
        if (shares.offer(intent)) return
        intent.getStringExtra("room")?.let {
            alerts.invokeMethod("openRoom", it)
            intent.removeExtra("room")
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        microphone?.onPermission(requestCode, grantResults)
        calls?.onPermission(requestCode)
        if (requestCode == 17861) {
            val ok = grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED
            HubAlerts.enable(this, ok)
            reply?.success(ok)
            reply = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shares = IncomingShares(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        shares.offer(intent, restored)
        composer = ComposerBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        microphone = Microphone(this, flutterEngine.dartExecutor.binaryMessenger)
        calls = Calls(this, flutterEngine.dartExecutor.binaryMessenger)
        Phone(this, flutterEngine.dartExecutor.binaryMessenger)
        Haptics(this, flutterEngine.dartExecutor.binaryMessenger)
        // A receiving app can open the URI after the chooser closes.
        Thread {
            val cutoff = System.currentTimeMillis() - 86_400_000L
            File(cacheDir, "composer").listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.deleteRecursively() }
            File(cacheDir, "image-shares").listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
        }.start()
        flutterEngine.platformViewsController.registry.registerViewFactory("modori/html", HtmlSpaceFactory(flutterEngine.dartExecutor.binaryMessenger))
        HomeWidgets.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        alerts = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "modori/alerts")
        alerts.setMethodCallHandler { call, result ->
            when (call.method) {
                "readThrough" -> {
                    if (call.argument<String>("base")?.trimEnd('/') == HubAlerts.prefs(this).getString("base", "")) {
                        HubAlerts.readThrough(this, call.argument<String>("room")!!, call.argument<Number>("seq")!!.toLong(),
                            call.argument<Number>("count")!!.toInt(), call.argument<List<String>>("ids").orEmpty())
                    }
                    result.success(null)
                }
                "newShare" -> {
                    val folder = File(cacheDir, "image-shares").apply { mkdirs() }
                    val suffix = MimeTypeMap.getSingleton().getExtensionFromMimeType(call.argument<String>("type")) ?: "img"
                    result.success(File.createTempFile("modori-", ".$suffix", folder).absolutePath)
                }
                "shareImage" -> {
                    val file = File(call.argument<String>("path")!!).canonicalFile
                    require(file.parentFile == File(cacheDir, "image-shares").canonicalFile && file.isFile)
                    val type = call.argument<String>("type")!!
                    require(type.startsWith("image/"))
                    val name = call.argument<String>("name")?.substringAfterLast('/')?.takeIf { it.isNotBlank() } ?: file.name
                    val uri = FileProvider.getUriForFile(this, "$packageName.updates", file, name)
                    val intent = Intent(Intent.ACTION_SEND).setType(type)
                        .putExtra(Intent.EXTRA_STREAM, uri)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    intent.clipData = ClipData.newUri(contentResolver, name, uri)
                    startActivity(Intent.createChooser(intent, null))
                    result.success(null)
                }
                "share" -> {
                    val intent = Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                    startActivity(Intent.createChooser(intent, null))
                    result.success(null)
                }
                "initialRoom" -> {
                    result.success(intent.getStringExtra("room"))
                    intent.removeExtra("room")
                }
                "profile" -> {
                    HubAlerts.prefs(this).edit().putString("assistantName", call.argument<String>("name")).apply()
                    HubAlerts.ensureChannel(this)
                    result.success(null)
                }
                "preview" -> {
                    HubAlerts.setPreview(this, call.argument<Boolean>("show") == true)
                    result.success(null)
                }
                "relay" -> Thread {
                    val state = PushRelay.state(this)
                    runOnUiThread { result.success(state) }
                }.start()
                "configure" -> {
                    HubAlerts.setPreview(this, call.argument<Boolean>("preview") != false)
                    val base = call.argument<String>("base").orEmpty().trimEnd('/')
                    val enable = call.argument<Boolean>("enable") == true
                    val prefs = HubAlerts.prefs(this)
                    if (prefs.getString("base", "") != base) {
                        HubAlerts.enable(this, false)
                        val edit = prefs.edit().putString("base", base).remove("cursor")
                        for (key in prefs.all.keys) if (key.startsWith("read.") || key.startsWith("last.") || key.startsWith("quota.time.")) edit.remove(key)
                        edit.apply()
                    }
                    RemainingWidget.refreshIfPlaced(this)
                    HomeWidgets.refreshIfPlaced(this)
                    if (enable && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        if (reply != null) return@setMethodCallHandler result.success(false)
                        reply = result
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 17861)
                    } else {
                        val allowed = enable && androidx.core.app.NotificationManagerCompat.from(this).areNotificationsEnabled()
                        if (allowed && PushRelay.mustAsk(this)) {
                            if (reply != null) return@setMethodCallHandler result.success(false)
                            reply = result
                            PushRelay.ask(this) { yes ->
                                HubAlerts.enable(this, yes)
                                reply?.success(yes)
                                reply = null
                            }
                        } else {
                            HubAlerts.enable(this, allowed)
                            result.success(allowed)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "modori/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "versionLabel" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                "versionCode" -> {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    result.success(if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong())
                }
                "cacheDir" -> result.success(File(cacheDir, "updates").apply { mkdirs() }.absolutePath)
                "install" -> {
                    if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success("needs-permission")
                    } else {
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(call.argument<String>("path")!!))
                        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success("opened")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
