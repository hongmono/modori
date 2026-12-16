// Disabled unless an operator configures a dedicated key file. Never use a shell default.
use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use image::{DynamicImage, Rgba, RgbaImage, codecs::jpeg::JpegEncoder};

fn input(prompt: String, reference: Option<Vec<u8>>) -> Result<V> {
    let mut parts = Vec::new();
    if let Some(bytes) = reference {
        let image = rig::decode(&bytes, true)?;
        let image = if image.width().max(image.height()) > 1024 {
            image.resize(1024, 1024, image::imageops::FilterType::Lanczos3)
        } else {
            image
        };
        let mut white = RgbaImage::from_pixel(image.width(), image.height(), Rgba([255; 4]));
        image::imageops::overlay(&mut white, &image.into_rgba8(), 0, 0);
        let mut jpeg = Vec::new();
        JpegEncoder::new_with_quality(&mut jpeg, 92)
            .encode_image(&DynamicImage::ImageRgba8(white).into_rgb8())?;
        parts.push(json!({"type":"image","mime_type":"image/jpeg","data":STANDARD.encode(jpeg)}));
    }
    let brief = if prompt.is_empty() {
        "Adapt the reference."
    } else {
        &prompt
    };
    parts.push(json!({"type":"text","text":format!(include_str!("prompt.txt"),brief)}));
    Ok(
        json!({"model":"gemini-nano-banana-3","input":parts,"store":false,
        "response_format":{"type":"image","background":"transparent","mime_type":"image/png","aspect_ratio":"1:1","image_size":"1K"}}),
    )
}
fn output(value: V) -> Result<Vec<u8>> {
    let content = items(&value["steps"])
        .iter()
        .filter(|step| step["type"] == "model_output")
        .flat_map(|step| items(&step["content"]))
        .find(|item| item["type"] == "image")
        .ok_or_else(|| anyhow!("no image"))?;
    let encoded = s(&content["data"]);
    ensure!(
        !encoded.is_empty() && encoded.len() <= 14_000_000,
        "invalid response"
    );
    Ok(STANDARD.decode(encoded)?)
}
pub(super) async fn image(prompt: String, reference: Option<Vec<u8>>) -> Result<Vec<u8>> {
    let path = envvar("MODORI_CHARACTER_KEY_FILE").ok_or_else(|| anyhow!("disabled"))?;
    let token = tokio::fs::read_to_string(path).await?;
    ensure!(!token.trim().is_empty(), "disabled");
    let body = tokio::task::spawn_blocking(move || input(prompt, reference)).await??;
    let mut response = reqwest::Client::builder()
        .https_only(true)
        .timeout(Duration::from_secs(180))
        .redirect(reqwest::redirect::Policy::none())
        .retry(reqwest::retry::never())
        .build()?
        .post("https://generativelanguage.googleapis.com/v1beta/interactions")
        .header("x-goog-api-key", token.trim())
        .header("Api-Revision", "2026-05-20")
        .json(&body)
        .send()
        .await?;
    ensure!(response.status().is_success(), "generator unavailable");
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await? {
        ensure!(
            bytes.len() + chunk.len() <= 16 * 1024 * 1024,
            "oversize response"
        );
        bytes.extend_from_slice(&chunk);
    }
    output(serde_json::from_slice(&bytes)?)
}
#[test]
fn offline_contract() {
    let body = input("test".into(), None).unwrap();
    assert_eq!(body["store"], false);
    assert!(s(&body["input"][0]["text"]).contains("test"));
    let sample =
        json!({"steps":[{"type":"model_output","content":[{"type":"image","data":"YWJj"}]}]});
    assert_eq!(output(sample).unwrap(), b"abc");
    assert!(output(json!({})).is_err());
}
