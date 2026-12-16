//! Draws the picture layer of a home-screen widget. The input is an SVG written by the
//! assistant. Scripts, network addresses, files and document entities are never used, so
//! the same drawing works offline on a phone and as a preview in the hub.
use anyhow::{bail, ensure, Context, Result};
use resvg::{
    tiny_skia::{Pixmap, Transform},
    usvg::{self, fontdb, roxmltree},
};
use std::{collections::HashMap, ops::Range, sync::Arc};

pub const MAX_SVG: usize = 524_288;
/// Elements after every `<use>` is expanded.
const MAX_NODES: usize = 20_000;
const MAX_IMAGE: usize = 4096;
const MAX_SIDE: f32 = 4096.0;
const FONTS: [&str; 5] = [
    "Pretendard",
    "Apple SD Gothic Neo",
    "Noto Sans CJK KR",
    "Noto Sans KR",
    "Arial",
];

pub struct Fonts(usvg::FontdbResolver);
impl Fonts {
    pub fn new(files: Vec<Vec<u8>>) -> Self {
        Self(usvg::FontdbResolver::new(move || {
            let mut db = fontdb::Database::new();
            for file in files {
                db.load_font_data(file);
            }
            defaults(db)
        }))
    }
    #[cfg(feature = "system-fonts")]
    pub fn system() -> Self {
        Self(usvg::FontdbResolver::new(|| {
            let mut db = fontdb::Database::new();
            db.load_system_fonts();
            defaults(db)
        }))
    }
}
/// An unknown or generic family falls back to the app font, or the nearest installed one.
fn defaults(mut db: fontdb::Database) -> fontdb::Database {
    let has = |name: &&&str| {
        db.faces()
            .any(|f| f.families.iter().any(|(n, _)| n == **name))
    };
    if let Some(name) = FONTS.iter().find(has) {
        db.set_serif_family(*name);
        db.set_sans_serif_family(*name);
        db.set_monospace_family(*name);
        db.set_cursive_family(*name);
        db.set_fantasy_family(*name);
    }
    db
}

/// Premultiplied RGBA, the layout an Android bitmap uses.
pub struct Picture {
    pub width: u32,
    pub height: u32,
    pixmap: Pixmap,
}
impl Picture {
    pub fn pixels(&self) -> &[u8] {
        self.pixmap.data()
    }
    pub fn png(&self) -> Result<Vec<u8>> {
        Ok(self.pixmap.encode_png()?)
    }
}

fn parse(svg: &str) -> Result<roxmltree::Document<'_>> {
    ensure!(svg.len() <= MAX_SVG, "SVG is larger than {MAX_SVG} bytes");
    // The parser refuses a DTD by default, which also rules out entities.
    let doc = roxmltree::Document::parse(svg).context("invalid SVG")?;
    ensure!(
        doc.root_element()
            .has_tag_name(("http://www.w3.org/2000/svg", "svg")),
        "the root must be an svg element with its namespace"
    );
    Ok(doc)
}

/// Reports what would silently be missing from the picture, and expansion that could not finish.
pub fn check(svg: &str) -> Result<()> {
    let doc = parse(svg)?;
    let mut ids = HashMap::new();
    for node in doc.descendants().filter(|n| n.is_element()) {
        let tag = node.tag_name().name();
        ensure!(
            !matches!(
                tag,
                "script"
                    | "foreignObject"
                    | "animate"
                    | "animateTransform"
                    | "animateMotion"
                    | "set"
                    | "video"
                    | "audio"
                    | "iframe"
            ),
            "<{tag}> cannot be drawn"
        );
        if let Some(id) = node.attribute("id") {
            ids.insert(id, node);
        }
        if let Some(href) = href(node) {
            ensure!(
                href.starts_with('#') || href.trim_start().starts_with("data:image/"),
                "pictures must be embedded as data:image"
            );
        }
    }
    fn count<'a>(
        node: roxmltree::Node<'a, 'a>,
        ids: &HashMap<&str, roxmltree::Node<'a, 'a>>,
        done: &mut HashMap<roxmltree::NodeId, usize>,
        depth: usize,
    ) -> Result<usize> {
        if let Some(total) = done.get(&node.id()) {
            return Ok(*total);
        }
        ensure!(
            depth < 64,
            "the SVG is nested too deeply or refers to itself"
        );
        let mut total = 1usize;
        for child in node.children().filter(|n| n.is_element()) {
            total = total.saturating_add(count(child, ids, done, depth + 1)?);
        }
        if node.tag_name().name() == "use" {
            if let Some(target) = href(node).and_then(|h| ids.get(h.trim_start_matches('#'))) {
                total = total.saturating_add(count(*target, ids, done, depth + 1)?);
            }
        }
        done.insert(node.id(), total);
        Ok(total)
    }
    let total = count(doc.root_element(), &ids, &mut HashMap::new(), 0)?;
    ensure!(total <= MAX_NODES, "the SVG has too many elements");
    Ok(())
}
fn href<'a>(node: roxmltree::Node<'a, 'a>) -> Option<&'a str> {
    node.attribute("href")
        .or_else(|| node.attribute(("http://www.w3.org/1999/xlink", "href")))
}

/// The widget decides the size. The viewBox and preserveAspectRatio of the SVG decide how
/// the drawing fits it, exactly as for an `<svg>` element filling a web page.
fn sized(svg: &str, width: f32, height: f32) -> Result<String> {
    let doc = parse(svg)?;
    let root = doc.root_element();
    let mut cuts: Vec<Range<usize>> = root
        .attributes()
        .filter(|a| a.namespace().is_none() && matches!(a.name(), "width" | "height"))
        .map(|a| a.range())
        .collect();
    cuts.sort_by_key(|r| std::cmp::Reverse(r.start));
    let mut text = svg.to_owned();
    for cut in cuts {
        text.replace_range(cut, "");
    }
    // Attributes follow the name, so removing them has not moved this position.
    let start = root.range().start + 1;
    let name = text[start..]
        .find(|c: char| c.is_whitespace() || c == '>' || c == '/')
        .context("invalid SVG")?;
    text.insert_str(
        start + name,
        &format!(" width=\"{width}\" height=\"{height}\""),
    );
    Ok(text)
}

fn resolvers(fonts: &Fonts) -> usvg::Resolvers<'_> {
    usvg::Resolvers {
        image_href: usvg::ImageHrefResolver {
            resolve_data: Box::new(|_, data: Arc<Vec<u8>>, _, _| {
                // A small file can claim a huge picture. Read its size before decoding.
                let size = imagesize::blob_size(&data).ok()?;
                if size.width > MAX_IMAGE || size.height > MAX_IMAGE {
                    return None;
                }
                Some(match imagesize::image_type(&data).ok()? {
                    imagesize::ImageType::Png => usvg::ImageKind::PNG(data),
                    imagesize::ImageType::Jpeg => usvg::ImageKind::JPEG(data),
                    imagesize::ImageType::Webp => usvg::ImageKind::WEBP(data),
                    _ => return None,
                })
            }),
            resolve_string: Box::new(|_, _, _| None),
        },
        font: &fonts.0,
    }
}

/// `width` and `height` use the same units as the SVG. `scale` is the screen density.
pub fn render(svg: &str, fonts: &Fonts, width: f32, height: f32, scale: f32) -> Result<Picture> {
    let (w, h) = ((width * scale).round(), (height * scale).round());
    ensure!(
        (1.0..=MAX_SIDE).contains(&w) && (1.0..=MAX_SIDE).contains(&h),
        "invalid size"
    );
    let options = usvg::Options {
        font_family: FONTS[0].into(),
        languages: vec!["ko".into(), "en".into()],
        max_depth: 64,
        ..Default::default()
    };
    let tree = usvg::Tree::from_str(&sized(svg, width, height)?, &options, &resolvers(fonts))?;
    let Some(mut pixmap) = Pixmap::new(w as u32, h as u32) else {
        bail!("invalid size")
    };
    let size = tree.size();
    resvg::render(
        &tree,
        Transform::from_scale(w / size.width(), h / size.height()),
        &mut pixmap.as_mut(),
    );
    Ok(Picture {
        width: w as u32,
        height: h as u32,
        pixmap,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    const NS: &str = "xmlns=\"http://www.w3.org/2000/svg\"";
    fn font() -> Fonts {
        Fonts::new(vec![include_bytes!(
            "../../../app/assets/fonts/Pretendard-Bold.otf"
        )
        .to_vec()])
    }
    fn at(p: &Picture, x: u32, y: u32) -> [u8; 4] {
        let i = ((y * p.width + x) * 4) as usize;
        p.pixels()[i..i + 4].try_into().unwrap()
    }

    #[test]
    fn fills_the_widget_and_keeps_transparency() {
        let svg = format!("<?xml version=\"1.0\"?><svg width=\"5\" {NS} height='7' viewBox=\"0 0 10 10\" preserveAspectRatio=\"none\"><rect width=\"5\" height=\"10\" fill=\"#f00\"/><rect x=\"5\" width=\"5\" height=\"10\" fill=\"#fff\" opacity=\".5\"/></svg>");
        let p = render(&svg, &font(), 100.0, 40.0, 2.0).unwrap();
        assert_eq!((p.width, p.height), (200, 80));
        assert_eq!(at(&p, 10, 70), [255, 0, 0, 255]);
        assert_eq!(at(&p, 150, 40), [128, 128, 128, 128]);
        let fitted = render(
            &svg.replace(" preserveAspectRatio=\"none\"", ""),
            &font(),
            100.0,
            40.0,
            1.0,
        )
        .unwrap();
        assert_eq!(at(&fitted, 2, 20), [0; 4]);
    }
    #[test]
    fn draws_korean_with_the_given_font() {
        let svg = format!("<svg {NS} viewBox=\"0 0 100 40\"><text x=\"5\" y=\"30\" font-size=\"24\" font-family=\"Georgia\">거실</text></svg>");
        let ink = |f: &Fonts| {
            render(&svg, f, 100.0, 40.0, 1.0)
                .unwrap()
                .pixels()
                .iter()
                .filter(|b| **b > 0)
                .count()
        };
        assert!(ink(&font()) > 100);
        assert_eq!(ink(&Fonts::new(vec![])), 0);
    }
    #[test]
    fn refuses_outside_content_and_endless_expansion() {
        let bad = |body: &str| check(&format!("<svg {NS}>{body}</svg>")).is_err();
        assert!(!bad("<circle r=\"3\"/>"));
        assert!(bad("<script>1</script>"));
        assert!(bad("<image href=\"https://example.com/a.png\"/>"));
        assert!(bad("<image href=\"/etc/passwd\"/>"));
        assert!(bad("<g id=\"a\"><use href=\"#a\"/></g>"));
        let mut bomb = "<g id=\"n0\"><path d=\"M0 0\"/></g>".to_owned();
        for i in 0..30 {
            bomb += &format!(
                "<g id=\"n{}\"><use href=\"#n{i}\"/><use href=\"#n{i}\"/></g>",
                i + 1
            );
        }
        assert!(bad(&bomb));
        assert!(check(&format!(
            "<!DOCTYPE svg [<!ENTITY a \"b\">]><svg {NS}>&a;</svg>"
        ))
        .is_err());
        assert!(check("<svg/>").is_err());
        // Drawing does not read files either, even without the check.
        let file = format!("<svg {NS} viewBox=\"0 0 9 9\"><image width=\"9\" height=\"9\" href=\"{}/../../app/android/app/src/main/res/drawable-xxxhdpi/ic_modori_notification.png\"/></svg>", env!("CARGO_MANIFEST_DIR"));
        assert!(render(&file, &font(), 9.0, 9.0, 1.0)
            .unwrap()
            .pixels()
            .iter()
            .all(|b| *b == 0));
    }
}
