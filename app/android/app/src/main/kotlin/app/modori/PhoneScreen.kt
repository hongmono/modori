package app.modori

/** One thing on another app's screen. [node] is what presses it; the rules below only read the rest. */
internal class Spot(
    val text: String = "",
    val desc: String = "",
    val hint: String = "",
    val id: String = "",
    val clickable: Boolean = false,
    val editable: Boolean = false,
    val list: Boolean = false,
    /** A list that goes on below what is in sight. */
    val more: Boolean = false,
    /** A list that also goes on above it. */
    val less: Boolean = false,
    val password: Boolean = false,
    val top: Int = 0,
    val bottom: Int = 0,
    val area: Int = 0,
    val left: Int = 0,
    val right: Int = 0,
    val kids: List<Spot> = emptyList(),
    val node: Any? = null,
) {
    /** The texts in it. Nothing below a password field is one of them. */
    val texts: List<String> by lazy {
        if (password) emptyList() else listOfNotNull(text.ifBlank { null }) + kids.flatMap { it.texts }
    }
    val label: String by lazy { if (password) "" else text.ifBlank { desc.ifBlank { kids.map { it.label }.filter(String::isNotBlank).joinToString(" · ") } } }

    fun all(): Sequence<Spot> = sequence {
        yield(this@Spot)
        if (!password) for (kid in kids) yieldAll(kid.all())
    }
}

/** What a number stands for until the next read. */
internal class Target(val spot: Spot, val above: List<Spot>)

/** A conversation as its screen names it. */
internal data class Chat(val to: String, val group: Boolean, val members: Int?, val open: Boolean)

/** A room or contact that fits the name that was looked for. */
internal data class Row(val title: String, val label: String, val cut: Boolean = false) {
    /** Whether this is [whole] with its text cut off by the edge of the list. */
    fun partOf(whole: Row) = cut && label.split(" · ").let { mine -> whole.label.split(" · ").containsAll(mine) }
}

internal enum class PhoneApp(val id: String, val pack: String, val messages: Boolean) {
    Messages("messages", "com.samsung.android.messaging", true),
    Kakao("kakao", "com.kakao.talk", true),
    Map("map", "com.nhn.android.nmap", false);

    companion object {
        fun of(id: String) = entries.firstOrNull { it.id == id }
        fun holding(pack: String?) = entries.firstOrNull { it.pack == pack }
    }
}

/** The screen of one allowed app: its windows from the top one down. */
internal class Page(val app: PhoneApp, val windows: List<Spot>) {
    private val top = windows.minOfOrNull { it.top } ?: 0
    private val height = ((windows.maxOfOrNull { it.bottom } ?: 0) - top).coerceAtLeast(1)
    private val spots = windows.flatMap { it.all() }

    val targets: List<Target>
    val lines: String

    init {
        val found = mutableListOf<Target>()
        val out = StringBuilder()
        fun quote(s: String) = "\"" + s.replace(Regex("\\s+"), " ").trim().let { if (it.length > 200) it.take(200) + "…" else it } + "\""
        fun number(spot: Spot, above: List<Spot>): Int {
            found += Target(spot, above)
            return found.size
        }
        fun walk(spot: Spot, above: List<Spot>, named: Boolean) {
            when {
                spot.password -> out.append("비밀번호 칸 (읽지 않음)\n")
                spot.editable -> {
                    out.append("[${number(spot, above)}] 입력 칸 ${quote(spot.text)}")
                    if (spot.hint.isNotBlank()) out.append(" 안내 ${quote(spot.hint)}")
                    out.append('\n')
                }
                spot.clickable -> {
                    out.append("[${number(spot, above)}] ${if (spot.label.isBlank()) "이름 없는 단추" else quote(spot.label)}\n")
                    for (kid in spot.kids) walk(kid, above + spot, true)
                }
                else -> {
                    if (!named && (spot.text.isNotBlank() || spot.desc.isNotBlank())) out.append(quote(spot.text.ifBlank { spot.desc })).append('\n')
                    for (kid in spot.kids) walk(kid, above + spot, named)
                }
            }
        }
        for (window in windows) walk(window, emptyList(), false)
        targets = found
        lines = out.toString()
    }

    /** The things that belong to no list: a name in a message or in a row names no conversation. */
    private fun outside(spot: Spot): List<Spot> = if (spot.list) emptyList() else listOf(spot) + spot.kids.flatMap(::outside)

    private fun path(from: Spot, to: Spot): List<Spot>? = if (from === to) listOf(from) else from.kids.firstNotNullOfOrNull { path(it, to) }?.let { listOf(from) + it }

    /** What stands in the same pane as [composer]: an unfolded phone shows a list or a search of other rooms beside it. */
    private fun pane(composer: Spot): List<Spot> {
        val path = windows.firstNotNullOfOrNull { path(it, composer) }.orEmpty()
        val pane = path.lastOrNull { it.bottom - it.top >= height * 2 / 5 } ?: return emptyList()
        return windows.flatMap(::outside).filter { (it.left + it.right) / 2 in pane.left..pane.right }
    }

    private fun names(spot: Spot, pattern: Regex) = pattern.containsMatchIn(spot.id) || pattern.containsMatchIn(spot.hint)
    private val fields = spots.filter { it.editable && !it.password }

    /** Where a name is typed: the recipient of a new message, or a search. */
    val finder: Spot? = if (!app.messages) null else fields.firstOrNull { finds(it) }
    private fun finds(spot: Spot) = when {
        names(spot, FINDER) -> true
        names(spot, COMPOSER) -> false
        else -> spot.bottom <= top + height * 3 / 10
    }

    /** Where a message is written. A field nobody can name counts as one. */
    val composer: Spot? = if (!app.messages) null else fields.filterNot(::finds).maxByOrNull { it.bottom }
    val query: String get() = finder?.text.orEmpty().trim()

    /** The conversation in sight, or null when the screen does not name it. */
    val chat: Chat? by lazy {
        val composer = composer ?: return@lazy null
        val spots = pane(composer)
        val finder = fields.firstOrNull { finds(it) && it in spots }
        val open = spots.any { it.bottom <= top + height / 4 && OPEN_CHAT.containsMatchIn(it.text + " " + it.desc) }
        if (finder != null) {
            // Chosen people stand beside the field. What is only typed in it is nobody yet.
            if (app != PhoneApp.Messages) return@lazy null
            val people = spots.filter { it !== finder && !it.editable && it.text.isNotBlank() && it.bottom > finder.top && it.top < finder.bottom && it.bottom <= composer.top }
                .map { it.text.trim() }.filterNot { TO_LABEL.matches(it) }.distinct()
            if (people.isEmpty()) null else Chat(people.joinToString(", "), people.size > 1, people.size.takeIf { it > 1 }, open)
        } else {
            val head = spots.filter { it.text.isNotBlank() && !it.editable && it.bottom <= top + height / 4 && it.bottom <= composer.top }
            val named = head.filter { !COUNT.matches(it.text.trim()) }.let { all -> all.filter { names(it, TITLE) }.ifEmpty { all.take(1) } }
            val title = named.firstOrNull()
            if (title == null || named.any { it.text.trim() != title.text.trim() }) null else {
                // A number before the title counts what is unread elsewhere.
                val end = COUNT_END.find(title.text.trim())
                val count = end?.groupValues?.get(1)?.toInt()
                    ?: spots.drop(spots.indexOf(title)).filter { it.bottom > title.top && it.top < title.bottom && it.bottom <= composer.top }.firstNotNullOfOrNull { spot ->
                        (if (spot === title) null else COUNT.matchEntire(spot.text.trim())) ?: MEMBERS.find(spot.desc)
                    }?.groupValues?.drop(1)?.first(String::isNotEmpty)?.toInt()
                val many = OTHERS.containsMatchIn(title.text) || title.text.contains(',')
                Chat(title.text.trim().removeSuffix(end?.value.orEmpty()).trim(), many || count != null && count > 1, count, open)
            }
        }
    }

    /** The one button that sends, in the row of the message. */
    val sender: Spot? get() {
        val composer = composer ?: return null
        return targets.filter { sends(it) && it.spot.bottom > composer.top && it.spot.top < composer.bottom }
            .map { it.spot }.singleOrNull()
    }

    private fun sends(target: Target) =
        target.spot.all().any { SEND.matches(it.text.trim()) || SEND.matches(it.desc.trim()) || sendId(it) } || target.above.any { it.clickable && sendId(it) }

    private fun sendId(spot: Spot) = spot.id.lowercase().let { it.contains("send") && !it.contains("sender") }

    /** The whole row of a list that holds [target], when it is one. */
    private fun row(target: Target): Spot? {
        val path = target.above + target.spot
        val list = path.indexOfLast { it.list }
        return if (list < 0) null else path.drop(list + 1).firstOrNull { it.clickable }
    }

    private fun shown(spot: Spot, list: Spot?) = Row(
        spot.texts.firstOrNull().orEmpty().trim(),
        spot.texts.joinToString(" · ") { it.trim() },
        list != null && (list.more && spot.bottom >= list.bottom || list.less && spot.top <= list.top),
    )

    /** The rows that fit the name typed in [finder]. A name in the title counts before one elsewhere in the row. */
    fun matches(): List<Pair<Spot, Row>> {
        val name = plain(query)
        if (name.isEmpty()) return emptyList()
        val rows = targets.mapNotNull { t -> row(t)?.takeIf { it === t.spot }?.let { it to shown(it, t.above.last { above -> above.list }) } }
        return rows.filter { plain(it.second.title).contains(name) }.ifEmpty { rows.filter { (_, r) -> plain(r.label).contains(name) } }
    }

    /** Every row that fitted so far: those of [known] that are out of sight, and those in sight. */
    fun candidates(known: List<Row>): List<Row> {
        val away = known.toMutableList()
        val here = matches().map { it.second }
        // The same row counts once, also when an edge of the list cut its text off before.
        for (row in here) (away.firstOrNull { it.label == row.label } ?: away.firstOrNull { it.partOf(row) || row.partOf(it) })?.let(away::remove)
        val all = away + here
        val name = plain(query)
        return all.filter { plain(it.title).contains(name) }.ifEmpty { all }
    }

    /** The list with the rows that fit. */
    fun results(): Spot? {
        val fits = matches().map { it.first }
        return spots.filter { list -> list.list && fits.any { it in list.all() } }.minByOrNull { it.all().count() }
    }

    /** Null when [target] may be pressed. [known] are matching rows seen before the list was scrolled, [through] says that the rows went by until none fitted. */
    fun refuses(target: Target, known: List<Row>, pick: String?, through: Boolean = false): String? {
        if (target.spot.password) return "password"
        val risky = RISKY.matches(target.spot.label.trim())
        // A map has calls and payments too.
        if (!app.messages) return if (risky) "not_allowed" else null
        if (sends(target)) return "send_button"
        if (target.spot.editable) return null
        val row = row(target)
        // In a conversation nothing is pressed: stickers, reactions, calls and payments go out at one touch.
        if (composer != null && (finder == null || row == null || query.isEmpty())) return "in_chat"
        if (risky) return "not_allowed"
        if (row == null || query.isEmpty()) return null
        if (row !== target.spot) return "use_row"
        val matches = matches()
        val chosen = matches.firstOrNull { it.first === row }?.second ?: return "not_a_match"
        val all = candidates(known)
        if (chosen !in all) return "not_a_match"
        // Nobody can say which of two equal rows he means.
        if (all.count { it.label == chosen.label } > 1) return "same_rows"
        if (pick != null) return if (chosen.label == pick) null else "ambiguous"
        if (all.size > 1) return "ambiguous"
        return if (!through && target.above.last { it.list }.more) "more_rows" else null
    }

    fun rowOf(target: Target): Row? = row(target)?.let { shown(it, null) }

    companion object {
        private val I = RegexOption.IGNORE_CASE
        private val FINDER = Regex("recipient|receiver|search|query|받는|수신|검색", I)
        private val COMPOSER = Regex("message|compos|chat|메시지|메세지|문자|내용", I)
        private val TITLE = Regex("title|name|contact|recipient", I)
        private val SEND = Regex("(문자|메시지|메세지|채팅|sms|mms)?\\s*(전송|보내기|발송|send)(\\s*(버튼|button|message|sms|mms))?", I)
        private val RISKY = Regex("(전화|통화|음성\\s?통화|보이스톡|영상\\s?통화|페이스톡|송금|결제|선물|삭제|나가기|차단|신고|초대|call|video call|delete|leave|block|pay)(\\s?(하기|걸기))?", I)
        private val OPEN_CHAT = Regex("오픈\\s?채팅|오픈\\s?프로필|open\\s?chat", I)
        private val TO_LABEL = Regex("(받는\\s?사람|수신인|to)\\s*:?", I)
        private val COUNT = Regex("\\(?(\\d{1,5})\\)?\\s*명?")
        private val COUNT_END = Regex("\\s*\\((\\d{1,5})\\)$")
        private val MEMBERS = Regex("(\\d{1,5})\\s*명|(?:참여자|대화상대|멤버|members?)\\D{0,5}(\\d{1,5})", I)
        private val OTHERS = Regex("외\\s*\\d+\\s*명")

        /** Two spellings of one name are the same here. */
        fun plain(s: String) = s.lowercase().replace(Regex("[\\s\\-]"), "").removeSuffix("님")
    }
}
