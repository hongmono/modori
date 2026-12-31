use super::*;
use crate::looks;
use image::{Delay, Frame, Rgba, RgbaImage, codecs::gif::GifEncoder};

const CHARACTER: &[u8] = include_bytes!("../../../../app/assets/character/character.riv");

fn picture(format: image::ImageFormat, w: u32, h: u32) -> Vec<u8> {
    let mut out = std::io::Cursor::new(vec![]);
    let img =
        image::DynamicImage::ImageRgba8(RgbaImage::from_pixel(w, h, Rgba([200, 90, 60, 255])));
    if format == image::ImageFormat::Jpeg {
        img.into_rgb8().write_to(&mut out, format).unwrap();
    } else {
        img.write_to(&mut out, format).unwrap();
    }
    out.into_inner()
}
fn gif(w: u32, h: u32, frames: u8) -> Vec<u8> {
    let mut out = vec![];
    let mut encoder = GifEncoder::new(&mut out);
    for i in 0..frames {
        let img = RgbaImage::from_pixel(w, h, Rgba([i * 40, 90, 60, 255]));
        encoder
            .encode_frame(Frame::from_parts(
                img,
                0,
                0,
                Delay::from_numer_denom_ms(100, 1),
            ))
            .unwrap();
    }
    drop(encoder);
    out
}
/// The image crate writes still WebP only. Wrap two stills in an animation.
fn webp() -> Vec<u8> {
    fn chunk(name: &[u8], data: &[u8]) -> Vec<u8> {
        let mut out = [name, &(data.len() as u32).to_le_bytes(), data].concat();
        out.resize(out.len().next_multiple_of(2), 0);
        out
    }
    let still = picture(image::ImageFormat::WebP, 16, 16);
    let frame = [
        &[0, 0, 0, 0, 0, 0, 15, 0, 0, 15, 0, 0, 100, 0, 0, 0][..],
        &still[12..],
    ]
    .concat();
    let body = [
        b"WEBP".to_vec(),
        chunk(b"VP8X", &[0x12, 0, 0, 0, 15, 0, 0, 15, 0, 0]),
        chunk(b"ANIM", &[0; 6]),
        chunk(b"ANMF", &frame),
        chunk(b"ANMF", &frame),
    ]
    .concat();
    chunk(b"RIFF", &body)
}
/// Header without extra keys, then one backboard, the given objects, one artboard.
fn riv(objects: &[u8]) -> Vec<u8> {
    [b"RIVE\x07\x00\x00\x00\x17\x00", objects, b"\x01\x00"].concat()
}
async fn upload(h: &Hub, app: bool, data: &[u8]) -> (u16, V) {
    let mut body = b"--x\r\nContent-Disposition: form-data; name=\"file\"; filename=\"../../evil.html\"\r\n\r\n".to_vec();
    body.extend(data);
    body.extend(b"\r\n--x--\r\n");
    let mut b = Request::post("/v1/channel-icons")
        .header(LOGIN_HEADER, USER)
        .header("content-type", "multipart/form-data; boundary=x");
    if app {
        b = b.header(APP_HEADER, "1");
    }
    let resp = served(h)
        .oneshot(b.body(Body::from(body)).unwrap())
        .await
        .unwrap();
    let code = resp.status().as_u16();
    let bytes = to_bytes(resp.into_body(), usize::MAX).await.unwrap();
    (code, serde_json::from_slice(&bytes).unwrap_or_default())
}
async fn bytes(h: &Hub, path: &str) -> Vec<u8> {
    let resp = served(h)
        .oneshot(
            Request::get(path)
                .header(LOGIN_HEADER, USER)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    to_bytes(resp.into_body(), usize::MAX)
        .await
        .unwrap()
        .to_vec()
}
fn refused(data: Vec<u8>) -> String {
    match looks::prepare(data) {
        Ok(_) => panic!("accepted"),
        Err(e) => e.to_string(),
    }
}

#[tokio::test]
async fn icon_uploads_keep_motion_and_shrink_stills() {
    let (_tmp, st) = fixture();
    let h = hub(st);
    assert_eq!(upload(&h, false, &gif(8, 8, 2)).await.0, 403);
    for (data, kind) in [
        (gif(8, 8, 3), "gif"),
        (webp(), "webp"),
        (CHARACTER.to_vec(), "riv"),
    ] {
        let (code, reply) = upload(&h, true, &data).await;
        assert_eq!((code, s(&reply["icon"]["type"])), (200, kind));
        assert_eq!(bytes(&h, s(&reply["icon"]["file"])).await, data);
    }
    for data in [
        picture(image::ImageFormat::Png, 1200, 600),
        picture(image::ImageFormat::Jpeg, 1200, 600),
        picture(image::ImageFormat::WebP, 1200, 600),
        gif(1200, 600, 1),
    ] {
        let (code, reply) = upload(&h, true, &data).await;
        assert_eq!((code, s(&reply["icon"]["type"])), (200, "png"));
        let still = image::load_from_memory(&bytes(&h, s(&reply["icon"]["file"])).await).unwrap();
        assert_eq!((still.width(), still.height()), (256, 128));
    }
    // An upload is not a message and changes nothing by itself.
    let st = h.store.lock().unwrap();
    assert_eq!(st.scalar("SELECT count(*) FROM messages", []).unwrap(), 0);
    assert!(st.events(0).unwrap().is_empty());
    assert_eq!(st.directory(false).unwrap()["looks"], json!({}));
}

#[test]
fn broken_heavy_and_unsafe_icons_are_refused() {
    assert_eq!(refused(b"<svg/>".to_vec()), "icon unsupported");
    assert_eq!(refused(vec![]), "icon unsupported");
    for data in [
        gif(32, 32, 3),
        webp(),
        picture(image::ImageFormat::Png, 32, 32),
        CHARACTER.to_vec(),
    ] {
        assert_eq!(refused(data[..data.len() * 2 / 3].to_vec()), "icon broken");
    }
    assert_eq!(refused(gif(2000, 1100, 2)), "icon too large");
    assert_eq!(
        refused([b"RIVE".to_vec(), vec![0; 4 << 20]].concat()),
        "icon too large"
    );
    // 70000 x 70000 in the header only.
    let mut bomb = picture(image::ImageFormat::Png, 4, 4);
    bomb[16..24].copy_from_slice(&[0, 1, 17, 112, 0, 1, 17, 112]);
    assert!(refused(bomb).starts_with("icon "));

    looks::prepare(riv(b"")).unwrap();
    assert_eq!(refused(riv(b"\x8d\x01\x00")), "icon has external file");
    assert_eq!(refused(riv(b"\x96\x03\x00")), "icon has sound");
    assert_eq!(refused(riv(b"\x91\x04\x00")), "icon has script");
    assert_eq!(
        refused(b"RIVE\x07\x00\x00\x00\x17\x00".to_vec()),
        "icon broken"
    );
    assert_eq!(
        refused(b"RIVE\x08\x00\x00\x00\x01\x00".to_vec()),
        "icon unsupported"
    );
    // An unknown key and a length past the end of the file.
    assert_eq!(refused(riv(b"\x01\xff\x7f\x00")), "icon broken");
    assert_eq!(
        refused(riv(b"\x6a\xd4\x01\xff\xff\xff\xff\xff\xff\xff\xff\xff\x01")),
        "icon broken"
    );
}

#[tokio::test]
async fn rows_are_renamed_and_restored_without_renaming_the_assistant() {
    let (_tmp, mut st) = fixture();
    st.c.channels
        .push(json!({"id":"inbox","title":"Inbox","kind":"chat","fixed":true}));
    st.c.extensions = vec![
        json!({"id":"reader","channels":[{"kind":"chat","id":"inbox","title":"Inbox"}],"enabled":true}),
        json!({"id":"board","surfaces":[{"kind":"tasks","id":"tasks","title":"Jobs"}],"enabled":true}),
    ];
    let config = st.c.clone();
    let space = st
        .create_space(&json!({"title":"Page","html":"<p>Hi</p>"}), true)
        .unwrap();
    let page = s(&space["id"]).to_owned();
    let h = hub(st);
    let save = |id: &str, body: V| {
        let (h, path) = (h.clone(), format!("channels/{id}"));
        async move { req(&h, &path, USER, true, Some(body)).await.0 }
    };
    let icon = upload(&h, true, &gif(8, 8, 2)).await.1["icon"].clone();
    let before = req(&h, "rooms", USER, false, None).await.1;
    assert_eq!(before["looks"], json!({}));

    assert_eq!(
        save("chat", json!({"title":" 수다 ","icon":icon})).await,
        200
    );
    assert_eq!(
        save("inbox", json!({"title":"소식","icon":{"name":"movie"}})).await,
        200
    );
    assert_eq!(save("tasks", json!({"icon":{"name":"star"}})).await, 200);
    assert_eq!(
        save(&page, json!({"title":"새 이름","revision":9,"icon":icon})).await,
        409
    );
    let after = req(&h, "rooms", USER, false, None).await.1;
    assert!(after["looks"].get(&page).is_none());
    assert_eq!(
        save(&page, json!({"title":"새 이름","revision":1,"icon":icon})).await,
        200
    );
    // An unchanged name needs no revision.
    assert_eq!(
        save(&page, json!({"title":"새 이름","icon":{"name":"home"}})).await,
        200
    );

    let after = req(&h, "rooms", USER, false, None).await.1;
    assert_eq!(
        after["looks"],
        json!({"chat":{"title":"수다","icon":icon},"inbox":{"icon":{"name":"movie"}},
            "tasks":{"icon":{"name":"star"}},page.clone():{"icon":{"name":"home"}}})
    );
    let title = |d: &V, id: &str| {
        items(&d["channels"])
            .iter()
            .find(|c| c["id"] == id)
            .unwrap()["title"]
            .clone()
    };
    // Version 0.1.89 reads these fields and the profile.
    assert_eq!(title(&after, "chat"), "Assistant");
    assert_eq!(
        req(&h, "profile", USER, false, None).await.1["name"],
        "Assistant"
    );
    assert_eq!(title(&after, "inbox"), "소식");
    assert_eq!(title(&after, &page), "새 이름");
    let typed: Directory = serde_json::from_value(after.clone()).unwrap();
    assert_eq!(serde_json::to_value(typed).unwrap(), after);

    for (id, body) in [
        ("chat", json!({})),
        ("chat", json!({"title":""})),
        ("chat", json!({"title":"가".repeat(61)})),
        ("chat", json!({"title":"a\nb"})),
        ("chat", json!({"color":"red"})),
        ("chat", json!({"icon":{"name":"../x"}})),
        ("chat", json!({"icon":{"name":"star","file":icon["file"]}})),
        ("chat", json!({"icon":"star"})),
        ("chat", json!({"icon":{"file":icon["file"],"type":"riv"}})),
        (
            "chat",
            json!({"icon":{"file":"/v1/files/../hub.sqlite","type":"gif"}}),
        ),
        (
            "chat",
            json!({"icon":{"file":"https://example.invalid/a.gif","type":"gif"}}),
        ),
    ] {
        assert_eq!(save(id, body.clone()).await, 400, "{body}");
    }
    assert_eq!(save("missing", json!({"icon":null})).await, 404);
    assert_eq!(
        req(&h, "rooms", USER, false, None).await.1["looks"],
        after["looks"]
    );

    // Kept across a restart, then every row returns to its default.
    let reopened = Store::open(config).unwrap();
    assert_eq!(reopened.looks().unwrap(), after["looks"]);
    drop(reopened);
    for id in ["chat", "inbox"] {
        assert_eq!(save(id, json!({"title":null,"icon":null})).await, 200);
    }
    assert_eq!(save("tasks", json!({"icon":null})).await, 200);
    let reset = json!({"title":null,"icon":null,"revision":2});
    assert_eq!(save(&page, reset.clone()).await, 200);
    // Already the original name, so there is nothing to change.
    assert_eq!(save(&page, reset).await, 200);
    let reset = req(&h, "rooms", USER, false, None).await.1;
    assert_eq!(reset["looks"], json!({}));
    assert_eq!(title(&reset, "inbox"), "Inbox");
    assert_eq!(title(&reset, &page), "Page");
    let last = h.store.lock().unwrap().events(0).unwrap().pop().unwrap();
    assert_eq!(
        (last.kind.as_str(), last.subject.as_str()),
        ("chat.updated", "navigation")
    );
}

#[tokio::test]
async fn a_chat_attachment_cannot_become_an_icon_and_dev_mode_is_read_only() {
    let (_tmp, mut st) = fixture();
    let files = vec![("photo.gif".into(), gif(8, 8, 2))];
    st.command(false, "chat", "send", &json!({"text":""}), files)
        .unwrap();
    let file = st.page("chat", 99).unwrap()["messages"][0]["attachments"][0]["id"].clone();
    let body = json!({"icon":{"file":format!("/v1/files/{}", s(&file)),"type":"gif"}});
    assert!(st.save_look("chat", &body).is_err());
    let mut dev = st.c.clone();
    dev.dev = true;
    let dev = hub(Store::open(dev).unwrap());
    assert_eq!(upload(&dev, true, &gif(8, 8, 2)).await.0, 403);
    assert_eq!(
        req(
            &dev,
            "channels/chat",
            USER,
            true,
            Some(json!({"icon":null}))
        )
        .await
        .0,
        403
    );
}

#[test]
fn a_chosen_screen_name_wins_over_its_file() {
    let (tmp, mut st) = fixture();
    fs::create_dir(tmp.path().join("screens")).unwrap();
    fs::write(
        tmp.path().join("screens/ledger.json"),
        include_bytes!("../../../../hub/examples/ledger.json"),
    )
    .unwrap();
    let title = |st: &mut Store| {
        st.capabilities().unwrap()["extensions"][0]["surfaces"][0]["title"].clone()
    };
    let original = title(&mut st);
    st.save_look("ledger", &json!({"title":"돈"})).unwrap();
    assert_eq!(title(&mut st), "돈");
    st.save_look("ledger", &json!({"title":null})).unwrap();
    assert_eq!(title(&mut st), original);
}
#[test]
fn a_renamed_chat_channel_has_one_name_in_the_list_and_the_room() {
    let (_tmp, mut st) = fixture();
    st.execute(
        "INSERT INTO rooms(id,title,tags) VALUES('tea','Tea','[]')",
        [],
    )
    .unwrap();
    let title = |st: &Store, list: &str, id: &str, engine: bool| {
        let d = st.directory(engine).unwrap();
        let row = items(&d[list]).iter().find(|x| x["id"] == id).unwrap();
        s(&row["title"]).to_owned()
    };
    let main = title(&st, "rooms", "chat", false);
    st.save_look("tea", &json!({"title":"차"})).unwrap();
    st.save_look("chat", &json!({"title":"수다"})).unwrap();
    assert_eq!(title(&st, "channels", "tea", false), "차");
    assert_eq!(title(&st, "rooms", "tea", false), "차");
    assert_eq!(title(&st, "rooms", "tea", true), "Tea");
    assert_eq!(title(&st, "rooms", "chat", false), main);
    st.save_look("tea", &json!({"title":null})).unwrap();
    assert_eq!(title(&st, "rooms", "tea", false), "Tea");
}

fn extension(st: &Store, id: &str, icon: &str) {
    let dir = st.c.workspace().join("extensions");
    fs::create_dir_all(dir.join("icons")).unwrap();
    fs::write(
        dir.join(format!("{id}.json")),
        json!({"name":id,"icon":icon,"channels":[{"id":id,"title":id,"kind":"chat"}]}).to_string(),
    )
    .unwrap();
}
fn list(st: &mut Store) -> Vec<V> {
    items(&st.icons().unwrap()["icons"]).to_vec()
}
fn icon_of(st: &mut Store, extension: &str) -> V {
    items(&st.capabilities().unwrap()["extensions"])
        .iter()
        .find(|e| e["id"] == extension)
        .unwrap()["icon"]
        .clone()
}
fn file_id(icon: &V) -> String {
    s(&icon["file"])
        .strip_prefix("/v1/files/")
        .unwrap()
        .to_owned()
}

#[tokio::test]
async fn uploads_join_the_list_once_and_deleting_one_restores_the_default() {
    let (_tmp, st) = fixture();
    let config = st.c.clone();
    let h = hub(st);
    let (first, second) = (gif(8, 8, 2), gif(8, 8, 3));
    let icon = upload(&h, true, &first).await.1["icon"].clone();
    let newer = upload(&h, true, &second).await.1["icon"].clone();
    assert_eq!(upload(&h, true, &first).await.1["icon"], icon);
    let look = json!({"title":"수다","icon":icon});
    assert_eq!(
        req(&h, "channels/chat", USER, true, Some(look)).await.0,
        200
    );
    let icons = req(&h, "channel-icons", USER, false, None).await.1;
    assert_eq!(
        icons["icons"],
        json!([{"file":newer["file"],"type":"gif","usedBy":[]},
            {"file":icon["file"],"type":"gif","usedBy":[{"id":"chat","title":"수다"}]}])
    );

    let delete = format!("channel-icons/{}/delete", file_id(&icon));
    let told = |ids: V| Some(json!({"usedBy":ids}));
    assert_eq!(req(&h, &delete, USER, false, told(json!([]))).await.0, 403);
    // The owner has not been told that a channel shows it.
    assert_eq!(req(&h, &delete, USER, true, told(json!([]))).await.0, 409);
    let done = req(&h, &delete, USER, true, told(json!(["chat"]))).await;
    assert_eq!(done.0, 200);
    assert_eq!(done.1["usedBy"], json!([{"id":"chat","title":"수다"}]));
    let rooms = req(&h, "rooms", USER, false, None).await.1;
    assert_eq!(rooms["looks"], json!({"chat":{"title":"수다"}}));
    assert_eq!(
        req(&h, &file_path(&icon), USER, false, None).await.0,
        404,
        "the file is gone too"
    );
    assert_eq!(
        req(&h, &delete, USER, true, told(json!(["chat"]))).await.0,
        404
    );
    let back = json!({"icon":icon});
    assert_eq!(
        req(&h, "channels/chat", USER, true, Some(back)).await.0,
        400
    );
    // The app's own icons are names, not files.
    let builtin = "channel-icons/movie/delete";
    assert_eq!(req(&h, builtin, USER, true, told(json!([]))).await.0, 404);

    let again = upload(&h, true, &first).await.1["icon"].clone();
    let mut reopened = Store::open(config).unwrap();
    let files: Vec<_> = list(&mut reopened)
        .iter()
        .map(|i| i["file"].clone())
        .collect();
    assert_eq!(files, [again["file"].clone(), newer["file"].clone()]);
}
fn file_path(icon: &V) -> String {
    s(&icon["file"]).strip_prefix("/v1/").unwrap().to_owned()
}

#[test]
fn drawings_and_extension_pictures_are_collected_and_stay_deleted() {
    let (_tmp, mut st) = fixture();
    let folder = st.c.workspace().join("extensions");
    let (mail, remote) = (
        picture(image::ImageFormat::Png, 20, 20),
        picture(image::ImageFormat::Png, 24, 24),
    );
    extension(&st, "mail", "icons/envelope.png");
    extension(&st, "tv", "remote.png");
    fs::write(folder.join("icons/envelope.png"), &mail).unwrap();
    fs::write(folder.join("remote.png"), &remote).unwrap();
    fs::write(folder.join("icons/huge.png"), vec![0; 65 * 1024]).unwrap();
    fs::write(folder.join("icons/half.png"), &mail[..40]).unwrap();
    st.poll_files().unwrap();
    let problems = st.file_problems().join("\n");
    assert!(problems.contains("extensions/icons/huge.png: 파일이 64KB보다 큼"));
    assert!(problems.contains("extensions/icons/half.png: 그림을 열 수 없음"));
    st.capabilities().unwrap();
    let by = |icons: &[V], id: &str| {
        icons
            .iter()
            .find(|i| i["usedBy"] == json!([{"id":id,"title":id}]))
            .cloned()
    };
    let icons = list(&mut st);
    assert_eq!(icons.len(), 2);
    let (envelope, tv) = (by(&icons, "mail").unwrap(), by(&icons, "tv").unwrap());

    // Another row may take it. The one that chose something else no longer counts.
    let chosen = json!({"file":envelope["file"],"type":"png"});
    st.save_look("tv", &json!({"icon":chosen})).unwrap();
    let icons = list(&mut st);
    assert_eq!(
        icons
            .iter()
            .find(|i| i["file"] == envelope["file"])
            .unwrap()["usedBy"],
        json!([{"id":"mail","title":"mail"},{"id":"tv","title":"tv"}])
    );
    assert_eq!(
        icons.iter().find(|i| i["file"] == tv["file"]).unwrap()["usedBy"],
        json!([])
    );

    st.delete_icon(&file_id(&envelope), &json!({"usedBy":["mail","tv"]}))
        .unwrap();
    assert!(!folder.join("icons/envelope.png").exists());
    assert_eq!(icon_of(&mut st, "mail"), V::Null);
    assert_eq!(st.looks().unwrap(), json!({}));
    // A picture outside the folder belongs to its extension and stays on disk.
    st.delete_icon(&file_id(&tv), &json!({"usedBy":["tv"]}))
        .unwrap();
    assert!(folder.join("remote.png").exists());
    for _ in 0..2 {
        st.poll_files().unwrap();
        assert_eq!(icon_of(&mut st, "tv"), V::Null);
        assert!(list(&mut st).is_empty());
    }

    // Drawn once more, it is wanted again.
    fs::write(folder.join("icons/envelope.png"), &mail).unwrap();
    st.poll_files().unwrap();
    assert!(icon_of(&mut st, "mail").is_string());
    assert!(by(&list(&mut st), "mail").is_some());
}

#[test]
fn icons_chosen_before_there_was_a_list_are_in_it() {
    let (_tmp, mut st) = fixture();
    let icon = st.save_icon(looks::prepare(gif(8, 8, 2)).unwrap()).unwrap();
    st.save_look("chat", &icon).unwrap();
    st.execute("DELETE FROM icons", []).unwrap();
    // The same picture was stored once per upload.
    let twin = st.save_icon(looks::prepare(gif(8, 8, 2)).unwrap()).unwrap();
    st.execute(
        "INSERT INTO rooms(id,title,tags) VALUES('tea','Tea','[]')",
        [],
    )
    .unwrap();
    st.save_look("tea", &twin).unwrap();
    st.execute("DELETE FROM icons", []).unwrap();
    let mut st = Store::open(st.c.clone()).unwrap();
    let icons = list(&mut st);
    assert_eq!(icons.len(), 1);
    assert_eq!(
        icons[0]["usedBy"],
        json!([{"id":"chat","title":"대화"},{"id":"tea","title":"Tea"}])
    );
    let looks = st.looks().unwrap();
    assert_eq!(looks["chat"]["icon"], looks["tea"]["icon"]);
}

#[test]
fn a_picture_that_cannot_be_kept_never_breaks_the_channel_list() {
    let (_tmp, mut st) = fixture();
    let folder = st.c.workspace().join("extensions");
    extension(&st, "mail", "mail.png");
    fs::write(folder.join("mail.png"), b"png").unwrap();
    extension(&st, "tv", "tv.png");
    fs::write(
        folder.join("tv.png"),
        picture(image::ImageFormat::Png, 9, 9),
    )
    .unwrap();
    // Nothing can be written where the pictures are kept.
    let kept = st.c.dir.join("attachments");
    fs::remove_dir_all(&kept).ok();
    fs::write(&kept, b"").unwrap();
    st.poll_files().unwrap();
    assert!(icon_of(&mut st, "mail").is_string());
    assert!(icon_of(&mut st, "tv").is_string());
    assert!(list(&mut st).is_empty());
}

#[test]
fn only_channels_in_the_list_count_as_users() {
    let (_tmp, mut st) = fixture();
    use base64::Engine as _;
    let icon =
        base64::engine::general_purpose::STANDARD.encode(picture(image::ImageFormat::Png, 9, 9));
    let space = |st: &mut Store, title: &str| {
        let made = st
            .create_space(&json!({"title":title,"html":"<p>Hi</p>"}), true)
            .unwrap();
        s(&made["id"]).to_owned()
    };
    let (kept, gone) = (space(&mut st, "Kept"), space(&mut st, "Gone"));
    st.c.extensions = vec![
        json!({"id":"two","name":"Two","enabled":true,"channels":[],"spaces":[kept,gone],
        "icon":format!("data:image/png;base64,{icon}")}),
    ];
    st.execute("UPDATE spaces SET archived=1 WHERE id=?", [&gone])
        .unwrap();
    assert_eq!(
        list(&mut st)[0]["usedBy"],
        json!([{"id":kept,"title":"Kept"}])
    );
}
