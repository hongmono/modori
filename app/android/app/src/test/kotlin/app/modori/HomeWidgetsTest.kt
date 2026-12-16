package app.modori

import android.content.Context
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class HomeWidgetsTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val now get() = System.currentTimeMillis()
    private fun iso(at: Long) = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssXXX", Locale.US).format(Date(at))

    @Before fun server() { HubAlerts.prefs(c).edit().putString("base", "https://hub.example.ts.net").commit() }

    private fun save(components: String, extra: String = "", offline: Boolean = false, age: Long = 0) {
        HomeWidgets.prefs(c).edit().clear().putString("placed.1", "w").putString("base", "https://hub.example.ts.net")
            .putString("feed", """{"widgets":[{"id":"w","title":"T","root":"root","components":$components$extra}]}""")
            .putLong("fetched", now - age).putBoolean("offline", offline).commit()
    }
    private fun draw(width: Float = 330f, height: Float = 180f): View =
        HomeWidgetViews(c, HomeWidgets.feed(c), 1).draw(width, height).apply(c, FrameLayout(c))
    private fun words(view: View): List<String> = when {
        view.visibility != View.VISIBLE -> emptyList()
        view is TextView -> listOf(view.text.toString())
        view is ViewGroup -> (0 until view.childCount).flatMap { words(view.getChildAt(it)) }
        else -> emptyList()
    }.filter { it.isNotEmpty() }

    private fun schedule(): String {
        val soon = now + 600_000
        return """[{"id":"root","component":"Column","children":["next","list"]},
          {"id":"next","component":"Countdown","label":"다음까지","empty":"없어요","items":[{"title":"지난 일","start":"${iso(now - 60_000)}"},{"title":"회의","start":"${iso(soon)}"}]},
          {"id":"list","component":"List","skip":"next","items":[
            {"title":"끝난 일","start":"${iso(now - 9_000_000)}","end":"${iso(now - 60_000)}"},
            {"title":"진행 중","start":"${iso(now - 60_000)}","end":"${iso(now + 600_000)}"},
            {"title":"회의","detail":"3층","start":"${iso(soon)}","end":"${iso(soon + 60_000)}"}]}]"""
    }
    @Test fun passedEventsDisappearWithoutTheHubAndSmallWidgetsKeepTheCountdown() {
        save(schedule(), offline = true)
        val all = words(draw())
        assertTrue(all.toString(), all.containsAll(listOf("다음까지", "10분 뒤", "회의", "진행 중")))
        assertFalse(all.contains("끝난 일"))
        assertEquals("The next event is not listed twice", 1, all.count { it == "회의" })
        assertTrue(all.last(), all.last().endsWith("기준 · 연결 안 됨"))
        val small = words(draw(150f, 90f))
        assertTrue(small.toString(), small.contains("10분 뒤"))
        assertFalse(small.toString(), small.contains("진행 중"))
    }
    @Test fun datesUseLocalDaysAndUnknownTimesStayVisible() {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(now))
        val day = JSONObject().put("start", today)
        assertEquals("종일", HomeWidgetTime.label(day, now))
        assertEquals(HomeWidgetTime.tomorrow(now), HomeWidgetTime.end(day))
        assertTrue(HomeWidgetTime.today(day, now))
        assertFalse(HomeWidgetTime.today(JSONObject().put("start", iso(now + 2 * 86_400_000)), now))
        assertNull(HomeWidgetTime.parse("2026-01-01 10:00"))
        assertNull(HomeWidgetTime.end(JSONObject()))
        assertEquals(HomeWidgetTime.parse("2026-01-01T01:00:00Z"), HomeWidgetTime.parse("2026-01-01T10:00:00.000+09:00"))
    }

    private fun lamp(state: String = "idle", on: Boolean = false, enabled: Boolean = true) =
        """[{"id":"root","component":"Row","children":["lamp"]},{"id":"lamp","component":"Toggle","label":"거실","value":$on,"state":"$state","enabled":$enabled,"on":"lamp-on","off":"lamp-off"}]"""
    @Test fun togglesShowOnlyConfirmedStates() {
        save(lamp()); assertEquals(listOf("거실", "꺼짐"), words(draw()))
        save(lamp(on = true)); assertEquals(listOf("거실", "켜짐"), words(draw()))
        save(lamp("pending")); assertEquals(listOf("거실", "바꾸는 중"), words(draw()))
        save(lamp("failed")); assertEquals(listOf("거실", "바꾸지 못했어요"), words(draw()))
        assertEquals(listOf("거실", "바꾸지\n못했어요"), words(draw(110f, 170f)))
        save(lamp("failed"), age = 120_000); assertEquals(listOf("거실", "꺼짐"), words(draw()))
        save(lamp(enabled = false)); assertEquals(listOf("거실", "연결 끊김"), words(draw()))
        save(lamp(), ""","stale":true"""); assertEquals("이전 값이에요", words(draw()).last())
    }
    @Test fun aTapShowsPendingAtOnceAndAnOldJobNeverSends() {
        save(lamp())
        HomeWidgets.tap(c, "w", "lamp", "lamp-on")
        assertEquals(listOf("거실", "바꾸는 중"), words(draw()))
        val node = JSONObject().put("id", "lamp").put("state", "idle")
        assertEquals("failed", HomeWidgets.state(c, "w", node, now + HomeWidgets.TAP_MS))
        assertEquals("idle", HomeWidgets.state(c, "w", node, now + HomeWidgets.TAP_MS + HomeWidgets.FAILED_MS))
        // The native library is absent here, so reaching the network would throw an Error.
        val at = JSONObject(HomeWidgets.prefs(c).getString("tap.w/lamp", null)!!).getLong("at")
        HomeWidgets.prefs(c).edit().putString("tap.w/lamp", JSONObject().put("at", at - 11_000).toString()).commit()
        HomeWidgets.perform(c, "w", "lamp", "lamp-on", at - 11_000)
        assertEquals(listOf("거실", "바꾸지 못했어요"), words(draw()))
    }
    @Test fun missingChoicesAndAnotherServerShowNoOldContent() {
        save(lamp())
        HomeWidgets.prefs(c).edit().putString("placed.1", "gone").commit()
        assertEquals(listOf("삭제된 위젯이에요", "다른 위젯 고르기"), words(draw()))
        assertEquals(listOf("삭제된 위젯이에요", "다른 위젯 고르기"), words(draw(150f, 150f)))
        HomeWidgets.prefs(c).edit().remove("placed.1").commit()
        assertEquals("위젯을 골라 주세요", words(draw()).single())
        save(lamp())
        HubAlerts.prefs(c).edit().putString("base", "https://other.example.ts.net").commit()
        assertNull(HomeWidgets.feed(c))
    }

    @Test fun timeLeftIsRoundedUpAndChangesOnlyWhenItsWordsDo() {
        val at = 1_800_000_000_000
        fun left(minutes: Double) = HomeWidgetTime.left(at, at - (minutes * 60_000).toLong())
        assertEquals(listOf("곧", "2분 뒤", "40분 뒤", "1시간 뒤", "1시간 10분 뒤", "3시간 뒤"), listOf(0.5, 1.5, 40.0, 60.0, 61.0, 175.0).map(::left))
        for (minutes in listOf(0.5, 1.5, 39.2, 60.0, 61.0, 175.0, 1439.0)) {
            val now = at - (minutes * 60_000).toLong()
            val next = HomeWidgetTime.nextLeft(at, now)
            assertTrue("$minutes", next > now)
            assertEquals(HomeWidgetTime.left(at, now), HomeWidgetTime.left(at, next - 1))
            if (next < at) assertNotEquals(HomeWidgetTime.left(at, now), HomeWidgetTime.left(at, next + 1))
        }
    }
    @Test fun aTransparentWidgetLeavesNothingBehindInReusedViews() {
        save(lamp(), ""","style":{"background":0,"text":"light"}""")
        val view = draw()
        val back = view.findViewById<ImageView>(R.id.hw_back)
        assertEquals(0, back.imageAlpha)
        assertEquals(c.getColor(R.color.hwb_text), view.findViewById<TextView>(R.id.hw_text).currentTextColor)
        HomeWidgets.prefs(c).edit().putString("placed.1", "gone").commit()
        HomeWidgetViews(c, HomeWidgets.feed(c), 1).draw(330f, 180f).reapply(c, view)
        assertEquals(255, back.imageAlpha)
    }
    // Real font widths. The default mode counts every letter as one pixel.
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Test fun theTimeLeftGetsSmallerInsteadOfBeingCutOff() {
        fun find(view: View, id: Int) = view.findViewById<TextView>(id)
        val at = iso(now + 4_800_000)
        fun event(title: String) = save("""[{"id":"root","component":"Countdown","items":[{"title":"$title","start":"$at"}]}]""")
        event("회의")
        val wide = draw(330f, 170f); val narrow = draw(140f, 170f)
        assertTrue(find(narrow, R.id.hw_clock).textSize < find(wide, R.id.hw_clock).textSize)
        assertEquals(View.GONE, find(wide, R.id.hw_below).visibility)
        // Below the time left when both do not fit side by side.
        event("아주 길어서 한 줄에 들어가지 않는 회의 제목")
        assertEquals(View.VISIBLE, find(draw(250f, 170f), R.id.hw_below).visibility)
    }

    @Test fun quietWordsTurnStrongWhileAPhotoShowsThroughTheCard() {
        fun colors(view: View): Set<Int> = when (view) {
            is TextView -> setOf(view.currentTextColor)
            is ViewGroup -> (0 until view.childCount).flatMap { colors(view.getChildAt(it)) }.toSet()
            else -> emptySet()
        }
        save(lamp(on = true)); assertEquals(2, colors(draw()).size)
        save(lamp(on = true), ""","style":{"background":80}""")
        assertEquals(setOf(c.getColor(R.color.hw_text)), colors(draw()))
    }

    @Test fun aCanvasPlacesPartsByPercentAndTheSizeChoosesThem() {
        save("""[{"id":"root","component":"Canvas","children":["a","b","lamp"]},
          {"id":"a","component":"Text","text":"넓음","box":[50,0,50,50],"when":{"minWidth":300}},
          {"id":"b","component":"Text","text":"좁음","box":[0,0,100,50],"when":{"maxWidth":299}},
          {"id":"lamp","component":"Toggle","look":"area","label":"거실","value":true,"state":"idle","enabled":true,"on":"on","off":"off","box":[0,50,100,50]}]""")
        val wide = draw()
        assertEquals(listOf("넓음"), words(wide))
        val density = c.resources.displayMetrics.density
        assertEquals((330 * 0.5f * density).toInt(), wide.findViewById<View>(R.id.hw_frame).paddingLeft)
        assertEquals("거실, 켜짐", wide.findViewById<View>(R.id.hw_control).contentDescription)
        assertEquals(listOf("좁음"), words(draw(150f, 150f)))
    }
}
