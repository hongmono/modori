package app.modori

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the phone lets the assistant read and press. All people here are invented. */
class PhoneScreenTest {
    private fun text(s: String, top: Int = 0, id: String = "", x: Int = 0) = Spot(text = s, id = id, left = x, right = x, top = top, bottom = top + 50)
    private fun button(s: String, top: Int = 0, id: String = "", desc: String = "") = Spot(text = s, desc = desc, id = id, clickable = true, top = top, bottom = top + 50)
    private fun field(s: String, top: Int, id: String = "", hint: String = "", x: Int = 0) = Spot(text = s, hint = hint, id = id, left = x, right = x, editable = true, clickable = true, top = top, bottom = top + 50)
    private fun row(vararg texts: String) = Spot(clickable = true, top = 200, bottom = 260, kids = texts.map { text(it, 200) })
    private fun list(vararg rows: Spot, more: Boolean = false) = Spot(list = true, more = more, top = 200, bottom = 800, kids = rows.toList())
    private fun page(vararg spots: Spot, app: PhoneApp = PhoneApp.Kakao) = Page(app, listOf(Spot(top = 0, bottom = 1000, kids = spots.toList())))
    private fun Page.press(label: String, pick: String? = null, known: List<Row> = emptyList()) = refuses(targets.first { it.spot.label.startsWith(label) }, known, pick)

    private fun room(title: String, vararg more: Spot, text: String = "안녕", hint: String = "메시지 입력") =
        page(text(title, 20, "title"), *more, text("지난 말", 400), button("", 900, desc = "이모티콘"), field(text, 900, hint = hint), button("전송", 900))
    private fun search(name: String, vararg rows: Spot, more: Boolean = false) = page(field(name, 20, hint = "검색"), list(*rows, more = more))

    @Test fun `a password is neither read nor numbered nor filled`() {
        val page = page(Spot(text = "hunter2", hint = "비밀번호", editable = true, password = true), button("확인"), Spot(clickable = true, kids = listOf(Spot(text = "hunter2", password = true))), app = PhoneApp.Map)
        assertFalse(page.lines.contains("hunter2"))
        assertEquals(listOf("확인", ""), page.targets.map { it.spot.label })
    }

    @Test fun `nothing but send presses a send button`() {
        for (send in listOf(button("전송"), button("", desc = "보내기"), button("", id = "send_button1"), button("", id = "btnSend"), Spot(clickable = true, kids = listOf(Spot(desc = "메시지 보내기"))), button("SEND"))) {
            val page = page(send)
            assertEquals("send_button", page.refuses(page.targets[0], emptyList(), null))
        }
        val inside = page(Spot(id = "send_layout", clickable = true, kids = listOf(button("그림"))))
        assertEquals("send_button", inside.press("그림"))
        assertNull(page(button("보낸 사람", id = "sender_name")).press("보낸 사람"))
    }

    @Test fun `inside a conversation nothing is pressed`() {
        assertEquals("in_chat", room("김민수").press("이모티콘"))
        assertEquals("in_chat", room("김민수", button("통화", 20)).press("통화"))
        // A field nobody can name counts as the message.
        assertEquals("in_chat", page(button("무엇"), field("", 900)).press("무엇"))
        assertEquals("not_allowed", page(button("송금하기")).press("송금"))
        assertNull(room("역", button("길찾기", 20)).let { Page(PhoneApp.Map, it.windows).press("길찾기") })
        assertEquals("not_allowed", page(button("전화"), app = PhoneApp.Map).press("전화"))
        assertEquals("not_allowed", page(button("결제"), app = PhoneApp.Map).press("결제"))
    }

    @Test fun `a name that fits several rooms waits for a choice`() {
        val one = row("김민수", "저녁")
        val two = row("김민수", "4", "회의")
        assertNull(search("김민수", one, row("이서연", "김민수 왔어?")).press("김민수"))
        assertEquals("ambiguous", search("민수", one, two).press("김민수 · 저녁"))
        assertNull(search("민수", one, two).press("김민수 · 4", pick = "김민수 · 4 · 회의"))
        assertEquals("ambiguous", search("민수", one, two).press("김민수 · 저녁", pick = "김민수 · 4 · 회의"))
        // Two rows that look the same cannot be told apart by a choice.
        assertEquals("same_rows", search("민수", one, row("김민수", "저녁")).press("김민수", pick = "김민수 · 저녁"))
        assertEquals("same_rows", search("민수", one, row("김민수", "저녁")).press("김민수"))
        assertEquals("ambiguous", search("민수", one).press("김민수", known = listOf(Row("김민수", "김민수 · 회의"))))
        assertEquals("not_a_match", search("민수", one, row("이서연")).press("이서연"))
        assertEquals("more_rows", search("민수", row("이서연"), one, more = true).press("김민수"))
        // Another match may stand further down until the rows went by.
        assertEquals("more_rows", search("민수", one, row("이서연"), more = true).press("김민수"))
        assertNull(search("민수", one, row("이서연"), more = true).let { it.refuses(it.targets[1], emptyList(), null, through = true) })
    }

    @Test fun `the screen names the room, its size and the message`() {
        assertEquals(Chat("김민수", false, null, false), room("김민수").chat)
        assertEquals(Chat("등산 모임", true, 12, false), room("등산 모임", text("12", 20)).chat)
        // The number before the title counts what is unread elsewhere.
        assertEquals(Chat("김민수", false, null, false), page(text("99", 20), text("김민수", 20), field("안녕", 900), button("전송", 900)).chat)
        assertTrue(room("영화", text("오픈채팅", 20)).chat!!.open)
        assertEquals("안녕", room("김민수").composer!!.text)
        assertEquals("전송", room("김민수").sender!!.text)
        assertNull(page(text("김민수"), field("안녕", 900), button("전송", 900), button("보내기", 900)).sender)
    }

    @Test fun `a row seen twice is one row`() {
        val whole = row("김민수", "저녁")
        // Its text was cut off at the edge of the list before.
        assertNull(search("민수", whole).press("김민수", known = listOf(Row("김민수", "김민수", cut = true))))
        // Complete and different, it is another one.
        assertEquals("ambiguous", search("민수", whole).press("김민수", known = listOf(Row("김민수", "김민수"))))
        assertEquals("ambiguous", search("민수", whole).press("김민수", known = listOf(Row("김민수", "김민수 · 회의", cut = true))))
        // Someone who only wrote the name is none.
        assertNull(search("민수", whole).press("김민수", known = listOf(Row("이서연", "이서연 · 민수 왔어?"))))
        assertEquals("not_a_match", search("민수", row("이서연", "민수 왔어?")).press("이서연", known = listOf(Row("김민수", "김민수 · 저녁"))))
    }

    @Test fun `a group is told by any sign of its members`() {
        assertEquals(Chat("등산 모임", true, 12, false), room("등산 모임 (12)").chat)
        assertEquals(Chat("등산 모임", true, 12, false), room("등산 모임", Spot(desc = "대화상대 12명", top = 20, bottom = 70)).chat)
    }

    @Test fun `only what stands over the message names the room`() {
        fun two(vararg left: Spot, title: String = "이서연") = Page(PhoneApp.Kakao, listOf(Spot(top = 0, bottom = 1000, kids = listOf(
            Spot(top = 0, bottom = 1000, right = 500, kids = left.toList()), text(title, 20, x = 600),
            Spot(top = 0, bottom = 1000, left = 500, right = 1000, kids = listOf(Spot(top = 90, bottom = 950, left = 500, right = 1000, kids = listOf(field("늦어요", 900, x = 700), button("전송", 900)))))))))
        // Beside it an unfolded phone shows a search or a list with another name.
        assertEquals("이서연", two(field("김민수", 20, hint = "검색"), list(row("김민수"))).chat!!.to)
        assertEquals("이서연", two(text("김민수", 20, "name")).chat!!.to)
        // Neither a message nor a row is a title, and two titles are none.
        assertNull(page(list(text("김민수", 210)).let { Spot(list = true, top = 0, bottom = 800, kids = it.kids) }, field("안녕", 900), button("전송", 900)).chat)
        assertNull(room("김민수", text("이서연", 20, "name")).chat)
        assertNull(page(field("김민수", 20, hint = "검색"), field("늦어요", 900, hint = "메시지 입력"), button("전송", 900)).chat)
    }

    @Test fun `a new message names the people beside the field`() {
        fun message(vararg chips: String) = page(text("새 메시지", 20), text("받는 사람", 100), *chips.map { text(it, 100) }.toTypedArray(), field("", 100, "recipients_editor_to", "이름"), field("늦어요", 900, "message_edit_text"), button("", 900, "send_button1"), app = PhoneApp.Messages)
        assertNull(message().chat)
        assertEquals(Chat("김민수", false, null, false), message("김민수").chat)
        assertEquals(Chat("김민수, 이서연", true, 2, false), message("김민수", "이서연").chat)
    }

    @Test fun `a long screen fits one answer`() {
        val lines = PhoneControl.cut((1..2000).joinToString("\n") { "\"가나다라마바사 $it\"" })
        assertTrue(lines.toByteArray().size < 12_000)
        assertTrue(lines.endsWith("(이 아래는 생략)"))
    }
}
