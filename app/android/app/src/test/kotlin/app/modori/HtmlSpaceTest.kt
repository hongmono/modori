package app.modori

import android.net.Uri
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], manifest = Config.NONE)
class HtmlSpaceTest {
    private fun request(value: String) = object : WebResourceRequest {
        override fun getUrl() = Uri.parse(value)
        override fun isForMainFrame() = true
        override fun isRedirect() = false
        override fun hasGesture() = true
        override fun getMethod() = "GET"
        override fun getRequestHeaders(): MutableMap<String, String> = mutableMapOf()
    }

    @Test fun onlyEmbeddedBytesLoadAndNoGesturesNavigate() {
        val view = offlineView(RuntimeEnvironment.getApplication()) {}
        val client = OfflineClient {}
        try {
            with(view.settings) {
                assertTrue(javaScriptEnabled)
                assertTrue(blockNetworkLoads)
                assertFalse(allowContentAccess)
                assertFalse(allowFileAccess)
                assertFalse(domStorageEnabled)
                assertFalse(javaScriptCanOpenWindowsAutomatically)
                assertEquals(WebSettings.MIXED_CONTENT_NEVER_ALLOW, mixedContentMode)
            }
            for (url in listOf("https://example.org/", "file:///tmp", "content://example", "intent://example")) {
                val r = request(url)
                assertTrue(client.shouldOverrideUrlLoading(view, r))
                assertEquals(403, client.shouldInterceptRequest(view, r)?.statusCode)
            }
            for (url in listOf("about:srcdoc", "data:text/html;base64,", "blob:null/example")) {
                assertNull(client.shouldInterceptRequest(view, request(url)))
            }
        } finally {
            view.destroy()
        }
    }
}
