package app.modori

import android.accessibilityservice.AccessibilityService
import android.app.Activity
import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.widget.LinearLayout
import android.widget.TextView
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** The app's side of it: whether the hub offers it at all, and the calls that come in for the service. */
internal class Phone(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "modori/phone").setMethodCallHandler { call, result ->
            when (call.method) {
                "offer" -> {
                    offer(activity, call.arguments == true)
                    result.success(null)
                }
                "run" -> PhoneControl.run(call.argument<String>("op")!!, call.argument<String>("args")!!) { result.success(it) }
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        /** Before Android 14 a protected window cannot be told from an open one. */
        private val possible = Build.VERSION.SDK_INT >= 34

        /** The parts are off as installed, so without a hub that asks for them no list of the phone names them. */
        fun offer(c: Context, on: Boolean) {
            val state = if (on && possible) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            for (part in listOf(PhoneControl::class.java, AssistantService::class.java, AssistantSessions::class.java, AssistantRecognizer::class.java)) {
                val name = ComponentName(c, part)
                if (c.packageManager.getComponentEnabledSetting(name) != state) c.packageManager.setComponentEnabledSetting(name, state, PackageManager.DONT_KILL_APP)
            }
        }
    }
}

/** Reads and presses in the allowed apps while a call is on. Nothing it reads is kept or logged. */
@RequiresApi(34)
class PhoneControl : AccessibilityService() {
    private class Refused(val code: String, val more: JSONObject.() -> Unit = {}) : Exception(code)
    private class Prepared(val id: String, val app: PhoneApp, val chat: Chat, val text: String)

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var changed = 0L
    @Volatile private var generation = 0
    @Volatile private var turn = 0
    @Volatile private var haltedTurn = -1

    // Only the worker touches these, and halt() through it.
    private var app: PhoneApp? = null
    private var last: Page? = null
    /** The rows that fitted the name in [sought], in every part of the list since it was typed. */
    private var seen = emptyList<Row>()
    private var sought = ""

    /** The list they stood in. */
    private var results: Any? = null
    private var through = false
    private var route: Pair<PhoneApp, Row>? = null
    @Volatile private var prepared: Prepared? = null

    private var strip: LinearLayout? = null
    private val rest: Runnable = Runnable { if (prepared == null) rest() else stay() }

    override fun onServiceConnected() {
        current = this
    }

    override fun onUnbind(intent: Intent?): Boolean {
        halt()
        if (current === this) current = null
        return false
    }

    override fun onInterrupt() = Unit

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        changed = SystemClock.uptimeMillis()
    }

    /** Takes the hands off at once. Work of this turn that comes later is refused too. */
    private fun halt() {
        generation++
        haltedTurn = turn
        worker.execute(::forget)
        main.post(::rest)
    }

    private fun forget() {
        app = null
        last = null
        seen = emptyList()
        results = null
        sought = ""
        through = false
        route = null
        prepared = null
    }

    private fun begin(op: String, args: JSONObject, reply: (String) -> Unit) {
        if (op == "stop") {
            turn = maxOf(turn, args.optInt("turn"))
            if (args.optBoolean("step")) {
                // Only what took too long is over, not what he asked for.
                generation++
                worker.execute(::forget)
            } else halt()
            if (args.optBoolean("home")) Calls.current?.front()
            log(op, "ok")
            return reply(answer("ok"))
        }
        val mine = generation
        val end = SystemClock.uptimeMillis() + LIMIT
        worker.execute {
            val out = try {
                turn = maxOf(turn, args.getInt("turn"))
                if (turn <= haltedTurn) throw Refused("stopped")
                Work(mine, end).run(op, args)
            } catch (e: Refused) {
                log(op, e.code)
                answer(e.code, e.more)
            } catch (e: Exception) {
                // The message of an exception can hold what is on the screen.
                log(op, "failed ${e.javaClass.simpleName}")
                answer("failed")
            }
            main.post { reply(out) }
        }
    }

    private fun log(op: String, code: String) {
        Log.i("ModoriPhone", "${app?.id ?: "-"} $op $code")
    }

    private inner class Work(private val mine: Int, private val end: Long) {
        fun alive() {
            if (mine != generation || !calling) throw Refused("stopped")
            if (SystemClock.uptimeMillis() > end) throw Refused("timeout")
        }

        private fun pause(ms: Long) {
            SystemClock.sleep(ms)
            alive()
        }

        fun run(op: String, args: JSONObject): String {
            alive()
            unlock()
            main.post(::show)
            var moved: Any? = null
            when (op) {
                "open" -> open(args)
                "read" -> Unit
                "tap" -> tap(args)
                "type" -> type(args)
                "scroll" -> moved = scroll(args.getString("direction") == "up")
                "back" -> {
                    look()
                    prepared = null
                    alive()
                    performGlobalAction(GLOBAL_ACTION_BACK)
                    settle()
                }
                "prepare_send" -> return prepare()
                "send" -> return send(args)
                else -> throw Refused("unknown")
            }
            val page = look()
            note(page, moved)
            last = page
            log(op, "ok")
            return answer("ok") {
                put("app", page.app.id)
                put("screen", cut(page.lines))
            }
        }

        /** [down] is the list that was just scrolled down, if any. */
        private fun note(page: Page, down: Any?) {
            val name = Page.plain(page.query)
            if (name != sought) {
                seen = emptyList()
                results = null
                sought = name
                through = false
            }
            // Only the list of the results tells that no more follow, not a page or a tab around it.
            if (down != null && down == results && page.results()?.more != true) through = true
            if (name.isEmpty()) return
            seen = page.candidates(seen)
            page.results()?.let { results = it.node }
        }

        /** Another app opens only on an unlocked phone. The first call shows the lock's own question, the next ones wait. */
        private fun unlock() {
            if (!locked()) return
            if (UnlockActivity.shown == null) {
                startActivity(Intent(this@PhoneControl, UnlockActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                throw Refused("locked")
            }
            while (locked()) {
                if (SystemClock.uptimeMillis() > end - 700) throw Refused("locked")
                pause(200)
            }
            pause(400)
        }

        private fun open(args: JSONObject) {
            val next = PhoneApp.of(args.getString("app")) ?: throw Refused("not_allowed")
            forget()
            val query = args.optString("query").trim()
            val intent = if (next == PhoneApp.Map && query.isNotEmpty()) {
                Intent(Intent.ACTION_VIEW, Uri.Builder().scheme("nmap").authority("search").appendQueryParameter("query", query).appendQueryParameter("appname", packageName).build()).setPackage(next.pack)
            } else packageManager.getLaunchIntentForPackage(next.pack)
            if (intent == null) throw Refused("not_installed")
            app = next
            alive()
            try {
                startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (_: android.content.ActivityNotFoundException) {
                throw Refused("not_installed")
            }
            while (front()?.root?.packageName != next.pack) {
                if (SystemClock.uptimeMillis() > end - 1500) throw Refused("other_app")
                pause(100)
            }
            settle()
        }

        private fun target(page: Page, args: JSONObject): Target = page.targets.getOrNull(args.getInt("n") - 1) ?: throw Refused("no_such_number")

        /** The numbers of the last read, still standing for the same things on the screen of now. */
        private fun aim(args: JSONObject): Pair<Page, Target> {
            val before = last ?: throw Refused("read_first")
            val old = target(before, args)
            val now = look()
            val same = now.targets.filter { it.spot.node == old.spot.node }.singleOrNull() ?: throw Refused("changed")
            if (same.spot.label != old.spot.label || same.spot.id != old.spot.id) throw Refused("changed")
            return now to same
        }

        private fun tap(args: JSONObject) {
            val (page, target) = aim(args)
            val pick = args.optString("pick").ifEmpty { null }
            page.refuses(target, seen, pick, through)?.let { code ->
                throw Refused(code) {
                    if (code == "ambiguous") put("rows", JSONArray(page.candidates(seen).map { JSONObject().put("title", it.title).put("label", it.label) }))
                }
            }
            prepared = null
            if (page.app.messages && !target.spot.editable) {
                val row = page.rowOf(target)
                route = if (row != null && page.query.isNotEmpty()) page.app to row else null
            }
            act(target.spot, AccessibilityNodeInfo.ACTION_CLICK)
            settle()
        }

        private fun type(args: JSONObject) {
            val text = args.getString("text")
            // A line break sends in some chat apps.
            if (text.any { it.isISOControl() }) throw Refused("one_line_only")
            val (page, target) = aim(args)
            if (target.spot.password) throw Refused("password")
            if (!target.spot.editable) throw Refused("not_a_field")
            prepared = null
            if (target.spot.node == page.finder?.node) route = null
            val node = target.spot.node as AccessibilityNodeInfo
            // Names are suggested only below a field that has the focus.
            if (!node.isFocused) node.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
            act(target.spot, AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text) })
            settle()
            if (node.refresh() && node.text?.toString().orEmpty() != text && !node.isShowingHintText) throw Refused("not_typed")
        }

        /** Returns the list when it went down. */
        private fun scroll(up: Boolean): Any? {
            val page = look()
            val lists = page.windows.flatMap { it.all() }.filter { it.list }
            val list = page.results() ?: lists.firstOrNull { it.node == results } ?: lists.maxByOrNull { it.area } ?: throw Refused("no_list")
            prepared = null
            alive()
            val moved = (list.node as AccessibilityNodeInfo).performAction(if (up) AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD else AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)
            if (!moved) throw Refused("end_of_list")
            settle()
            return if (up) null else list.node
        }

        private fun message(page: Page): Pair<Chat, String> {
            val text = page.composer?.text.orEmpty()
            if (text.isBlank()) throw Refused("no_message")
            if (text.length > 300) throw Refused("too_long")
            val chat = page.chat ?: throw Refused("no_recipient")
            if (chat.open) throw Refused("open_chat")
            return chat to text
        }

        /** Reads who and what from the screen. The room must be the one that was looked up by name. */
        private fun prepare(): String {
            prepared = null
            val page = look()
            last = page
            if (!page.app.messages) throw Refused("not_allowed")
            val (chat, text) = message(page)
            val (app, row) = route ?: throw Refused("no_room_choice")
            if (app != page.app || Page.plain(row.title) != Page.plain(chat.to)) throw Refused("no_room_choice")
            if (page.sender == null) throw Refused("no_send_button")
            val ready = Prepared(UUID.randomUUID().toString(), page.app, chat, text)
            prepared = ready
            log("prepare_send", "ok")
            return answer("ok") {
                put("id", ready.id)
                put("app", ready.app.id)
                put("to", chat.to)
                put("group", chat.group)
                if (chat.members != null) put("members", chat.members)
                put("text", text)
            }
        }

        private fun send(args: JSONObject): String {
            // One yes is one try, whatever comes of it.
            val ready = prepared
            prepared = null
            if (ready == null || ready.id != args.getString("id")) throw Refused("not_prepared")
            if (args.getString("to") != ready.chat.to || args.getString("text") != ready.text || args.getBoolean("group") != ready.chat.group) throw Refused("changed")
            look()
            // The check for protected windows takes a moment, so the last look comes after it.
            val page = look(protected = false)
            if (page.app != ready.app || message(page) != ready.chat to ready.text) throw Refused("changed")
            act(page.sender ?: throw Refused("no_send_button"), AccessibilityNodeInfo.ACTION_CLICK)
            route = null
            var code = "unsure"
            try {
                while (code == "unsure") {
                    pause(150)
                    if (look(protected = false).composer?.text != ready.text) code = "sent"
                }
            } catch (_: Refused) {
                // It was pressed. What stopped the look afterwards does not take that back.
            }
            log("send", code)
            return answer(code) { put("app", ready.app.id) }
        }

        private fun act(spot: Spot, action: Int, args: Bundle? = null) {
            alive()
            if (!(spot.node as AccessibilityNodeInfo).performAction(action, args)) throw Refused("not_pressed")
        }

        /** Until the app has been still for a moment. */
        private fun settle() {
            val from = SystemClock.uptimeMillis()
            pause(250)
            while (SystemClock.uptimeMillis() - changed < 250 && SystemClock.uptimeMillis() - from < 2500) pause(50)
        }

        /** The screen of the opened app, and of no other. */
        fun look(protected: Boolean = true): Page {
            alive()
            if (locked()) throw Refused("locked")
            val mine = app ?: throw Refused("open_first")
            val front = front() ?: throw Refused("other_app")
            if (front.root?.packageName != mine.pack) throw Refused("other_app")
            val shown = applications().filter { it.root?.packageName == mine.pack }
            if (protected) for (window in shown) if (secure(window.id)) throw Refused("protected")
            val spots = shown.mapNotNull { window -> window.root?.takeIf { it.packageName == mine.pack }?.let { spot(it, mine.pack, 0) } }
            if (spots.isEmpty()) throw Refused("other_app")
            // Another app that came up while this one was read is not to be answered with it.
            if (front()?.root?.packageName != mine.pack) throw Refused("other_app")
            alive()
            return Page(mine, spots)
        }

        /** Android refuses a picture of a protected window. The picture of any other is dropped unseen. */
        private fun secure(window: Int): Boolean {
            repeat(3) {
                val done = CountDownLatch(1)
                var code = -1
                takeScreenshotOfWindow(window, { it.run() }, object : TakeScreenshotCallback {
                    override fun onSuccess(screenshot: ScreenshotResult) {
                        screenshot.hardwareBuffer.close()
                        code = 0
                        done.countDown()
                    }

                    override fun onFailure(errorCode: Int) {
                        code = errorCode
                        done.countDown()
                    }
                })
                done.await(1500, TimeUnit.MILLISECONDS)
                if (code == 0) return false
                if (code == ERROR_TAKE_SCREENSHOT_SECURE_WINDOW) return true
                pause(340)
            }
            throw Refused("not_readable")
        }
    }

    private fun locked() = getSystemService(KeyguardManager::class.java).isKeyguardLocked || !getSystemService(PowerManager::class.java).isInteractive

    private fun applications() = windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION && !it.isInPictureInPictureMode }

    private fun front(): AccessibilityWindowInfo? {
        val open = applications()
        val focused = open.firstOrNull { it.isFocused } ?: open.firstOrNull { it.isActive }
        val top = open.firstOrNull() ?: return null
        // A window of another app over the focused one hides what would be pressed.
        return if (focused == null || top.root?.packageName != focused.root?.packageName && covers(top, focused)) top else focused
    }

    private fun covers(top: AccessibilityWindowInfo, under: AccessibilityWindowInfo): Boolean {
        val (a, b) = Rect() to Rect()
        top.getBoundsInScreen(a)
        under.getBoundsInScreen(b)
        return top.layer > under.layer && Rect.intersects(a, b)
    }

    private fun spot(node: AccessibilityNodeInfo, pack: String, depth: Int): Spot? {
        if (!node.isVisibleToUser || node.packageName != pack || depth > 60) return null
        val box = Rect().also(node::getBoundsInScreen)
        val password = node.isPassword
        val name = node.className?.toString().orEmpty()
        val list = node.collectionInfo != null || node.isScrollable || name.endsWith("RecyclerView") || name.endsWith("ListView")
        return Spot(
            text = if (password || node.isShowingHintText) "" else node.text?.toString().orEmpty(),
            desc = if (password) "" else node.contentDescription?.toString().orEmpty(),
            hint = if (password) "" else node.hintText?.toString().orEmpty(),
            id = node.viewIdResourceName?.substringAfter('/').orEmpty(),
            clickable = node.isClickable && node.isEnabled,
            editable = node.isEditable,
            list = list,
            more = list && AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD in node.actionList,
            less = list && AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD in node.actionList,
            password = password,
            top = box.top,
            bottom = box.bottom,
            area = box.width() * box.height(),
            left = box.left,
            right = box.right,
            kids = if (password) emptyList() else (0 until node.childCount).mapNotNull { i -> node.getChild(i)?.let { spot(it, pack, depth + 1) } },
            node = node,
        )
    }

    /** "모도리가 조작 중 · 멈추기". A touch on it stops, and so does one anywhere else. */
    private fun show() {
        if (!calling || turn <= haltedTurn) return
        stay()
        if (strip != null) return
        Calls.current?.operating(true)
        val dp = resources.displayMetrics.density
        fun label(text: String, bold: Boolean) = TextView(this).apply {
            this.text = text
            textSize = 14f
            setTextColor(Color.WHITE)
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
            gravity = Gravity.CENTER
            minHeight = (40 * dp).toInt()
        }
        val view = LinearLayout(this).apply {
            background = GradientDrawable().apply {
                setColor(0xF037773F.toInt())
                cornerRadius = 20 * dp
            }
            setPadding((16 * dp).toInt(), 0, (16 * dp).toInt(), 0)
            addView(label(getString(R.string.phone_control_on, getString(R.string.app_name)) + "  ·  ", false))
            addView(label(getString(R.string.phone_control_stop), true).apply { contentDescription = getString(R.string.phone_control_stop) })
            setOnTouchListener { _, event ->
                // Android also reports a press of this service as a touch outside. That one comes from no device.
                val his = event.actionMasked == MotionEvent.ACTION_OUTSIDE && event.deviceId != 0
                if (his || event.actionMasked == MotionEvent.ACTION_DOWN) {
                    log("touch", "stopped")
                    halt()
                }
                true
            }
        }
        val place = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL }
        getSystemService(WindowManager::class.java).addView(view, place)
        strip = view
    }

    /** The sign, and with it his touch, stays while a message waits for his yes. */
    private fun stay() {
        main.removeCallbacks(rest)
        main.postDelayed(rest, 30_000)
    }

    private fun rest() {
        main.removeCallbacks(rest)
        strip?.let { getSystemService(WindowManager::class.java).removeViewImmediate(it) }
        strip = null
        Calls.current?.operating(false)
    }

    companion object {
        /** What the caller waits, less the way back. */
        private const val LIMIT = 7000L
        private const val SCREEN_BYTES = 11_000

        @Volatile private var current: PhoneControl? = null

        /** Only while a call is on does anything here work. */
        @Volatile var calling = false
            set(on) {
                field = on
                if (Build.VERSION.SDK_INT < 34) return
                current?.apply {
                    if (!on) halt()
                    // Turns are counted anew in every call.
                    turn = 0
                    haltedTurn = -1
                }
            }

        fun run(op: String, args: String, reply: (String) -> Unit) {
            val service = if (Build.VERSION.SDK_INT >= 34) current else null
            when {
                service == null -> reply(answer("off"))
                !calling -> reply(answer("no_call"))
                else -> service.begin(op, JSONObject(args), reply)
            }
        }

        private fun answer(code: String, more: JSONObject.() -> Unit = {}) = JSONObject().put("code", code).apply(more).toString()

        /** An answer to the caller holds 15 KB. */
        internal fun cut(lines: String): String {
            var size = 0
            val kept = lines.lineSequence().takeWhile { line -> size += line.toByteArray().size + 3; size < SCREEN_BYTES }.joinToString("\n")
            return if (size < SCREEN_BYTES) kept else "$kept\n(이 아래는 생략)"
        }
    }
}

/** Asks for the fingerprint or the code, over the lock. Only the owner opens it. */
class UnlockActivity : Activity() {
    private var asked = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < 27) return finish()
        shown = this
        setShowWhenLocked(true)
        setTurnScreenOn(true)
    }

    /** Android turns the question down as long as the one who asks is not on the screen. */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || asked || Build.VERSION.SDK_INT < 27) return
        asked = true
        getSystemService(KeyguardManager::class.java).requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
            override fun onDismissSucceeded() = finish()
            override fun onDismissCancelled() = finish()
            override fun onDismissError() = finish()
        })
    }

    override fun onDestroy() {
        if (shown === this) shown = null
        super.onDestroy()
    }

    companion object {
        @Volatile var shown: UnlockActivity? = null
            private set
    }
}
