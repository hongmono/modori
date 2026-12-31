//! What the foreman found, drawn in the chat instead of told: a day in the
//! calendar, a table, a chart. The chat says one sentence and the hub puts the
//! card and the buttons under it, so a question never comes without them.
//!
//! - A card is made of the blocks of `content.rs`, which the hub checks. It comes
//!   from the foreman's reply alone, never from the text of a message.
//! - A button answers the foreman directly. The user may also just say it, and
//!   then the card closes with those words.
//! - When the work is done, its card shows how it is now.
use super::*;

/// Before the label of a button that was pressed.
pub const ANSWERED: &str = "The user answered: ";
pub const KEY: &str = "modori-hub-task-";
/// What words cannot show as well. Everything else is said in the words above.
const KINDS: [&str; 4] = ["calendar", "table", "bar_chart", "line_chart"];

/// The one block of a card, or nothing when it cannot be drawn.
pub fn checked(card: &V) -> V {
    let list = items(card);
    if list.is_empty() {
        return V::Null;
    }
    let known = list.len() == 1 && KINDS.contains(&s(&list[0]["type"]));
    let mut m = json!({});
    if !known || content::blocks(&mut m, card, &|_| Ok(String::new())).is_err() {
        eprintln!("a card of the foreman cannot be drawn");
        return V::Null;
    }
    m["blocks"].take()
}
/// The answers to a question that can only be yes or no.
pub fn yes_or_no(text: &str) -> Option<V> {
    let last = text.trim().lines().last()?;
    let last = last
        .trim_end_matches('?')
        .rsplit(['.', '!', '?'])
        .next()?
        .trim();
    let open = [
        "언제",
        "어디",
        "무엇",
        "무슨",
        "뭐",
        "뭘",
        "몇",
        "누구",
        "누가",
        "어떤",
        "어떻",
        "어느",
        "얼마",
        "왜",
        "아니면",
    ];
    (text.trim().ends_with("까요?") && !open.iter().any(|w| last.contains(w)))
        .then(|| json!(["네", "아니요"]))
}
/// A button of a card. False for every other event.
pub async fn takes(h: &Hub, event: &V) -> bool {
    let Some(id) = s(&event["key"]).strip_prefix(KEY) else {
        return false;
    };
    if !engine::acknowledged(event) || !foreman::on(&h.c) {
        return false;
    }
    let mut said = json!({"id":id,"text":format!("{ANSWERED}{}", s(&event["label"]))});
    let room = s(&event["channelId"]);
    if works::is(room) {
        said["thread"] = json!(room);
    }
    // With words of their own come the files.
    let own: Vec<String> = match event["kind"] == "message" {
        true => vec![s(&event["id"]).into()],
        false => vec![],
    };
    if h.run(move |st| st.task_send(&said, &own)).await.is_err() {
        eprintln!("cannot pass on an answer");
    }
    engine::received(h, event).await;
    h.notify();
    true
}
impl Store {
    fn card_of(&self, task: &str) -> Result<Option<(String, V)>> {
        let row = self
            .query_row(
                "SELECT room,data FROM messages WHERE json_extract(data,'$.question.key')=? ORDER BY seq DESC LIMIT 1",
                [format!("{KEY}{task}")],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        Ok(match row {
            Some((room, data)) => Some((room, serde_json::from_value(data)?)),
            None => None,
        })
    }
    /// The user answered in the chat instead of pressing a button.
    pub(super) fn close_card(&self, task: &str, words: &str) -> Result<()> {
        let Some((room, mut m)) = self.card_of(task)?.filter(|(_, m)| !flag(&m["closed"])) else {
            return Ok(());
        };
        m["closed"] = json!(true);
        m["answer"] = json!(threads::answer(words));
        self.save_message(&room, &m)?;
        self.change(&room, "chat.updated")
    }
    /// Asks in the thread of `work` what the foreman wants to know for `task`.
    pub(super) fn ask_in_thread(
        &mut self,
        work: &str,
        task: &str,
        text: &str,
        more: &V,
    ) -> Result<()> {
        self.taken_out(work)?;
        let options = &more["options"];
        // The buttons show them.
        let listed = works::asking(&json!({"question":"","options":options}));
        let question = text.strip_suffix(&listed).unwrap_or(text);
        let event = json!({"workId":task,"channelId":work,"options":options,"card":more["card"]});
        if !items(options).is_empty() && matches!(self.show_card(&event, question), Ok(Some(_))) {
            return Ok(());
        }
        // Without choices the owner writes the answer.
        let options = match items(options).is_empty() {
            true => json!(["알아서 해 주세요"]),
            false => options.clone(),
        };
        let body = json!({"key":format!("{KEY}{task}"),"question":question,"options":options,"multi":false,"other":true});
        self.command(true, work, "ask", &body, vec![]).map(drop)
    }
    /// The task whose question is open in this thread.
    pub(super) fn asked_in_thread(&self, work: &str) -> Result<Option<String>> {
        Ok(self
            .query_row(
                "SELECT json_extract(data,'$.question.key') FROM messages WHERE room=? AND json_extract(data,'$.question.key') LIKE ?
                 AND coalesce(json_extract(data,'$.closed'),0)=0 ORDER BY seq DESC LIMIT 1",
                params![work, format!("{KEY}%")],
                |r| r.get(0),
            )
            .optional()?)
    }
    /// Posts what the foreman reported with `words` above it. Nothing when an
    /// earlier card shows it now, so that the words are all there is to send.
    pub(super) fn show_card(&mut self, event: &V, words: &str) -> Result<Option<V>> {
        let task = s(&event["workId"]);
        let options = items(&event["options"]);
        let mut card = items(&event["card"]).to_vec();
        if options.is_empty()
            && let Some((room, mut m)) = self.card_of(task)?
        {
            let keep = |b: &&V| b["type"] == "buttons";
            let old = items(&m["blocks"]);
            let first = old.first().filter(|b| b["type"] == "text").cloned();
            let last = old.iter().find(keep).cloned();
            card.splice(0..0, first);
            card.extend(last);
            let mut new = json!({"attachments":[]});
            content::blocks(&mut new, &json!(card), &|_| Ok(String::new()))?;
            m["blocks"] = new["blocks"].take();
            m["text"] = new["text"].take();
            self.save_message(&room, &m)?;
            return Ok(None);
        }
        card.insert(0, json!({"type":"text","text":words}));
        if !options.is_empty() {
            card.push(json!({"type":"buttons","key":format!("{KEY}{task}"),"options":options,"multi":false,"other":true}));
        }
        let room = s(&event["channelId"]).to_owned();
        let body = json!({"text":"","blocks":card});
        self.command(true, &room, "send", &body, vec![]).map(Some)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_a_question_with_two_answers_gets_yes_and_no() {
        for (text, asks) in [
            ("금요일 3시에 등록할까요?", true),
            ("표를 찾았어요. 예매할까요?", true),
            ("언제로 할까요?", false),
            ("3시로 할까요, 아니면 4시로 할까요?", false),
            ("어디에 있을까요? 찾았어요.", false),
            ("등록했어요.", false),
        ] {
            assert_eq!(yes_or_no(text).is_some(), asks, "{text}");
        }
    }
    #[test]
    fn a_card_is_one_block_that_shows_what_words_cannot() {
        let day = json!([{"type":"calendar","days":[{"date":"2027-01-08","events":[]}]}]);
        assert_eq!(checked(&day)[0]["day"], "2027-01-08");
        for bad in [
            json!([]),
            json!([{"type":"buttons","key":"k","options":["네"]}]),
            json!([{"type":"image","file":0}]),
            json!([{"type":"key_value","key":"상태","value":"켜짐"}]),
            json!([{"type":"checklist","items":[{"text":"확인","done":true}]}]),
            json!([day[0], day[0]]),
            json!([{"type":"calendar","days":[{"date":"내일","events":[]}]}]),
            json!([{"type":"calendar","days":[{"date":"2027-01-08","events":[{"title":"치과","start":"세 시"}]}]}]),
        ] {
            assert!(checked(&bad).is_null(), "{bad}");
        }
    }
}
