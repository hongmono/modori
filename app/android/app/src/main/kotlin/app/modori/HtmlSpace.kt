package app.modori

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.view.KeyEvent
import android.view.View
import android.webkit.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.util.UUID

internal class HtmlSpaceFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?) =
        HtmlSpace(context, MethodChannel(messenger, "modori/html/$viewId"))
}

internal class OfflineClient(private val loaded: (WebView) -> Unit) : WebViewClient() {
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
        // loadDataWithBaseURL is surfaced as a data: main-frame request by some Chromium versions.
        if (request.url.scheme in setOf("data", "blob") || request.url.toString() == "about:srcdoc") null
        else WebResourceResponse("text/plain", "utf-8", 403, "Blocked", emptyMap(), ByteArrayInputStream(byteArrayOf()))
    override fun onPageFinished(view: WebView, url: String) = loaded(view)
}

@SuppressLint("SetJavaScriptEnabled")
@Suppress("DEPRECATION")
internal fun offlineView(context: Context, loaded: (WebView) -> Unit) = WebView(context).apply {
    setBackgroundColor(Color.TRANSPARENT)
    settings.apply {
        blockNetworkLoads = true
        allowContentAccess = false
        allowFileAccess = false
        allowFileAccessFromFileURLs = false
        allowUniversalAccessFromFileURLs = false
        domStorageEnabled = false
        databaseEnabled = false
        setGeolocationEnabled(false)
        cacheMode = WebSettings.LOAD_NO_CACHE
        mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        javaScriptCanOpenWindowsAutomatically = false
        setSupportMultipleWindows(true)
        javaScriptEnabled = true
    }
    webViewClient = OfflineClient(loaded)
    // The default chrome client rejects window creation, permissions and file pickers.
    webChromeClient = WebChromeClient()
    setDownloadListener { _, _, _, _, _ -> }
    isLongClickable = false
    setOnLongClickListener { true }
    if (android.os.Build.VERSION.SDK_INT >= 26) importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
}

// One ephemeral local origin and one private message port per platform view.
// No network URL, cookies, login headers or Android JS interfaces are passed in.
internal class HtmlSpace(context: Context, private val channel: MethodChannel) : PlatformView {
    private val origin = Uri.parse("https://${UUID.randomUUID()}.invalid")
    private var port: WebMessagePort? = null
    private var disposed = false
    private val view = offlineView(context) { page ->
        if (!disposed && port == null) {
            val pair = page.createWebMessageChannel()
            port = pair[0]
            pair[0].setWebMessageCallback(object : WebMessagePort.WebMessageCallback() {
                override fun onMessage(port: WebMessagePort, message: WebMessage) {
                    val text = message.data ?: return
                    if (disposed || text.length > 131200) return
                    if (text.startsWith("{\"op\":\"drawn\"")) onScreen(page) { channel.invokeMethod("request", text) }
                    else channel.invokeMethod("request", text)
                }
            })
            page.postWebMessage(WebMessage("bind", arrayOf(pair[1])), origin)
            channel.invokeMethod("ready", null)
        }
    }

    // The page is drawn in another process and reaches this view later. The callback
    // comes when the view's next drawing has it. The app takes that drawing into its
    // own picture a frame after, and shows it the next.
    private fun onScreen(page: WebView, then: () -> Unit) {
        fun frames(left: Int) {
            if (disposed) return
            if (left == 0) then() else page.postOnAnimation { frames(left - 1) }
        }
        page.postVisualStateCallback(0, object : WebView.VisualStateCallback() {
            override fun onComplete(requestId: Long) {
                page.invalidate()
                frames(3)
            }
        })
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "start" && !disposed) {
                // A document over the conversation closes with Escape. A space keeps the key for its page.
                if (call.argument<Boolean>("escape") == true) view.setOnKeyListener { _, code, event ->
                    if (code != KeyEvent.KEYCODE_ESCAPE) return@setOnKeyListener false
                    if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) channel.invokeMethod("escape", null)
                    true
                }
                val html = context.assets.open("space-host.html").bufferedReader().use { it.readText() }
                view.loadDataWithBaseURL("$origin/", html, "text/html", "UTF-8", null)
                result.success(null)
            } else if (call.method == "update" && !disposed) {
                port?.postMessage(WebMessage(call.arguments as String))
                result.success(null)
            } else result.notImplemented()
        }
    }

    override fun getView(): View = view

    override fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        port?.close()
        port = null
        view.stopLoading()
        view.destroy()
    }
}
