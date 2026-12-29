use super::*;
use image::{
    DynamicImage, ImageDecoder, ImageFormat, ImageReader, RgbaImage,
    imageops::{self, FilterType::Lanczos3},
};
use std::{collections::HashMap, io::Cursor};

const TEMPLATE: &[u8] = include_bytes!("../../../../app/assets/character/character.riv");
const PNG: &[u8] = b"\x89PNG\r\n\x1a\n";

pub(crate) fn decode(bytes: &[u8], reference: bool) -> Result<DynamicImage> {
    let mut reader = ImageReader::new(Cursor::new(bytes)).with_guessed_format()?;
    let format = reader.format();
    ensure!(
        format == Some(ImageFormat::Png)
            || reference
                && matches!(
                    format,
                    Some(ImageFormat::Jpeg | ImageFormat::Gif | ImageFormat::WebP)
                ),
        "wrong type"
    );
    let mut limits = image::Limits::default();
    limits.max_alloc = Some(if reference { 256 << 20 } else { 64 << 20 });
    reader.limits(limits);
    let mut decoder = reader.into_decoder()?;
    let (w, h) = decoder.dimensions();
    let pixels = u64::from(w) * u64::from(h);
    ensure!(
        pixels <= if reference { 36_000_000 } else { 2048 * 2048 },
        "oversize"
    );
    let orientation = decoder.orientation()?;
    let mut img = DynamicImage::from_decoder(decoder)?;
    if reference {
        img.apply_orientation(orientation);
    }
    Ok(img)
}

fn png(img: &RgbaImage) -> Result<Vec<u8>> {
    let mut out = Cursor::new(Vec::new());
    img.write_to(&mut out, ImageFormat::Png)?;
    Ok(out.into_inner())
}

fn body(bytes: &[u8]) -> Result<RgbaImage> {
    ensure!(bytes.len() <= 10 * 1024 * 1024, "oversize");
    let image = decode(bytes, false)?;
    ensure!(
        image.color().has_alpha() && image.width() >= 256 && image.height() >= 256,
        "invalid layer"
    );
    let image = image.into_rgba8();
    let (width, height) = image.dimensions();
    let (mut left, mut top, mut right, mut bottom, mut count) = (width, height, 0, 0, 0u32);
    for (x, y, pixel) in image.enumerate_pixels() {
        if pixel[3] < 65 {
            continue;
        }
        count += 1;
        left = left.min(x);
        top = top.min(y);
        right = right.max(x + 1);
        bottom = bottom.max(y + 1);
    }
    ensure!(count > 0, "empty");
    let (w, h) = (right - left, bottom - top);
    let ratio = w as f64 / h as f64;
    ensure!(
        w >= 128
            && h >= 128
            && (0.62..=1.95).contains(&ratio)
            && count * 100 >= 36 * w * h
            && count * 100 <= 96 * width * height,
        "invalid silhouette"
    );
    let crop = imageops::crop_imm(&image, left, top, w, h);
    let scale = (640. / w as f64).min(536. / h as f64);
    let size = |n| (n as f64 * scale).round() as u32;
    let pixels = imageops::resize(&*crop, size(w), size(h), Lanczos3);
    let mut out = RgbaImage::new(640, 536);
    imageops::overlay(
        &mut out,
        &pixels,
        ((640 - size(w)) / 2).into(),
        (536 - size(h)).into(),
    );
    for y in [232, 270] {
        for x in [226, 320, 414] {
            ensure!(out.get_pixel(x, y)[3] >= 200, "missing face")
        }
    }
    Ok(out)
}

// Parse only the bundled template, never user-supplied Rive data. FileAssetContents
// stores a varint size and PNG. Keep the mesh, timelines, eyes and mouth intact.
fn varint(out: &mut Vec<u8>, mut len: usize) {
    while len >= 128 {
        out.push(len as u8 | 128);
        len >>= 7;
    }
    out.push(len as u8);
}
pub(super) fn assemble(bytes: &[u8]) -> Result<(Vec<u8>, Vec<u8>)> {
    let body = body(bytes)?;
    let blank_ear = png(&RgbaImage::new(174, 136))?;
    let shade = png(&RgbaImage::new(240, 152))?;
    let mut out = Vec::with_capacity(TEMPLATE.len());
    let mut layers = HashMap::new();
    let mut offset = 0;
    let mut copied = 0;
    while let Some(i) = TEMPLATE[offset..].windows(8).position(|v| v == PNG) {
        let start = offset + i;
        let field = TEMPLATE[offset..start]
            .windows(3)
            .rposition(|v| v == [106, 212, 1])
            .ok_or_else(|| anyhow!("missing asset"))?
            + offset;
        let name = TEMPLATE[offset..field]
            .windows(3)
            .rposition(|v| v == [105, 203, 1])
            .ok_or_else(|| anyhow!("missing name"))?
            + offset;
        let key =
            std::str::from_utf8(&TEMPLATE[name + 4..name + 4 + usize::from(TEMPLATE[name + 3])])?;
        let prefix = field + 3;
        ensure!((1..=4).contains(&(start - prefix)), "invalid template");
        let len: usize = TEMPLATE[prefix..start]
            .iter()
            .enumerate()
            .map(|(i, b)| usize::from(b & 127) << (7 * i))
            .sum();
        offset = start + len;
        ensure!(
            len > 32 && offset <= TEMPLATE.len() && &TEMPLATE[offset - 8..offset - 4] == b"IEND",
            "invalid PNG"
        );
        layers.insert(key, &TEMPLATE[start..offset]);
        let replacement = match key {
            "body" => png(&body)?,
            "ear_L" | "ear_R" => blank_ear.clone(),
            "shade_L" | "shade_R" => shade.clone(),
            _ => continue,
        };
        out.extend_from_slice(&TEMPLATE[copied..prefix]);
        varint(&mut out, replacement.len());
        out.extend(replacement);
        copied = offset;
    }
    ensure!(
        layers.len() == 19 && layers.contains_key("body"),
        "invalid template"
    );
    out.extend_from_slice(&TEMPLATE[copied..]);
    ensure!(out.len() <= 4194304, "oversize rig");
    let mut still = RgbaImage::new(512, 512);
    for (name, x, y, scale) in [
        ("body", 256, 270, 0.625),
        ("cheek_L", 173, 281, 0.355),
        ("cheek_R", 339, 281, 0.355),
        ("eye_L", 198, 257, 0.66),
        ("eye_R", 314, 257, 0.66),
        ("mouth", 256, 271, 0.64),
    ] {
        let layer = if name == "body" {
            body.clone()
        } else {
            decode(
                layers.get(name).ok_or_else(|| anyhow!("missing layer"))?,
                false,
            )?
            .into_rgba8()
        };
        let size = |n| (n as f64 * scale).round() as u32;
        let scaled = imageops::resize(&layer, size(layer.width()), size(layer.height()), Lanczos3);
        imageops::overlay(
            &mut still,
            &scaled,
            x - i64::from(scaled.width() / 2),
            y - i64::from(scaled.height() / 2),
        );
    }
    Ok((out, png(&imageops::resize(&still, 192, 192, Lanczos3))?))
}
