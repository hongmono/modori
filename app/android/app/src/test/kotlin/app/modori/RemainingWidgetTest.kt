package app.modori

import android.content.Context
import android.widget.FrameLayout
import android.widget.TextView
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class RemainingWidgetTest {
    @Test fun transparentTextUsesRemainingAndMissingIsNotZero() {
        val c: Context = RuntimeEnvironment.getApplication()
        val data = JSONObject("""{"providers":[
          {"id":"agy","five":{"remaining":99}},
          {"id":"codex","five":{"remaining":0},"week":{"remaining":53}},
          {"id":"claude","at":"2026-01-01T01:00:00.000Z","five":{"remaining":null},"week":{"remaining":33}}]}""")
        val view = RemainingWidget.render(c, data).apply(c, FrameLayout(c))
        fun text(id: Int) = view.findViewById<TextView>(id).text.toString()
        assertNull(view.background)
        assertEquals("", text(R.id.claude_five))
        assertEquals("33%", text(R.id.claude_week))
        assertEquals("0%", text(R.id.codex_five))
        assertEquals("53%", text(R.id.codex_week))
        assertEquals("99%", text(R.id.agy_five))
        assertEquals("알 수 없음", text(R.id.agy_week))
        assertTrue(view.hasOnClickListeners())
        assertTrue(text(R.id.claude_name).startsWith("Claude  "))
        val offline = RemainingWidget.render(c, null).apply(c, FrameLayout(c))
        assertEquals(text(R.id.claude_name), offline.findViewById<TextView>(R.id.claude_name).text)
        assertEquals("33%", offline.findViewById<TextView>(R.id.claude_week).text)
        assertEquals("이전 값", offline.findViewById<TextView>(R.id.claude_five).text)
        assertEquals("알 수 없음", offline.findViewById<TextView>(R.id.codex_week).text)
        data.getJSONArray("providers").getJSONObject(2).put("stale", true)
        val stale = RemainingWidget.render(c, data).apply(c, FrameLayout(c))
        assertEquals("이전 값", stale.findViewById<TextView>(R.id.claude_five).text)
        assertEquals("33%", stale.findViewById<TextView>(R.id.claude_week).text)
    }
}
