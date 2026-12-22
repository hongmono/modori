use crate::{
    api::Upload,
    transport::{client, validate, Transport},
};
use anyhow::{bail, ensure, Result};
use reqwest::{
    multipart::{Form, Part},
    Url,
};
use sha2::{Digest, Sha256};
use std::{sync::OnceLock, time::Duration};
use tokio::{
    fs::File,
    io::{AsyncReadExt, AsyncWriteExt},
};
use tokio_util::io::ReaderStream;

async fn part(file: Upload) -> Result<(Part, u64)> {
    let (part, len) = if let Some(path) = file.path {
        let input = File::open(path).await?;
        let len = input.metadata().await?.len();
        (
            Part::stream_with_length(reqwest::Body::wrap_stream(ReaderStream::new(input)), len),
            len,
        )
    } else {
        let bytes = file
            .bytes
            .ok_or_else(|| anyhow::anyhow!("파일 크기를 읽을 수 없어요."))?;
        let len = bytes.len() as u64;
        (Part::bytes(bytes), len)
    };
    Ok((part.file_name(file.name), len))
}

pub(crate) async fn avatar(h: &Transport, file: Upload) -> Result<String> {
    let mime = match file
        .name
        .rsplit('.')
        .next()
        .unwrap_or_default()
        .to_lowercase()
        .as_str()
    {
        "png" => "image/png",
        "jpeg" | "jpg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        _ => anyhow::bail!("지원하지 않는 사진 형식이에요."),
    };
    let (part, len) = part(file).await?;
    ensure!(
        len > 0 && len <= 10 * 1024 * 1024,
        "사진은 10 MB까지 가능해요."
    );
    let form = Form::new().part("file", part.mime_str(mime)?);
    let url = h.url(&["profile", "avatar"])?;
    let reply = h
        .send(h.client.post(url).multipart(form), false, 60)
        .await?;
    ensure!(reply.status() == 200, "사진을 업로드하지 못했어요.");
    let data: serde_json::Value = serde_json::from_slice(&reply.bytes().await?)?;
    let path = data["avatar"].as_str().unwrap_or_default();
    ensure!(
        path.starts_with("/v1/files/"),
        "사진 주소가 올바르지 않아요."
    );
    Ok(path.to_owned())
}

pub(crate) fn refusal(code: &str) -> Option<&'static str> {
    Some(match code {
        "icon unsupported" => "PNG, JPEG, GIF, WebP, Rive 파일만 쓸 수 있어요.",
        "icon too large" => "그림이 너무 커요. 더 작거나 짧은 파일을 골라 주세요.",
        "icon broken" => "파일이 깨져서 열 수 없어요.",
        "icon has external file" => {
            "파일 밖의 글꼴이나 그림을 쓰는 Rive예요. 파일 안에 포함해서 내보내 주세요."
        }
        "icon has script" => "스크립트가 든 Rive는 쓸 수 없어요.",
        "icon has sound" => "소리가 든 Rive는 쓸 수 없어요.",
        _ => return None,
    })
}

pub(crate) async fn icon(h: &Transport, file: Upload) -> Result<String> {
    let (part, len) = part(file).await?;
    ensure!(
        len > 0 && len <= 10 * 1024 * 1024,
        "그림은 10 MB까지 올릴 수 있어요."
    );
    let url = h.url(&["channel-icons"])?;
    let reply = h
        .send(
            h.client.post(url).multipart(Form::new().part("file", part)),
            false,
            60,
        )
        .await?;
    let status = reply.status();
    let data: serde_json::Value = serde_json::from_slice(&reply.bytes().await?).unwrap_or_default();
    if status != 200 {
        let reason = data["error"].as_str().and_then(refusal);
        bail!(reason.unwrap_or(if status == 404 {
            "허브를 업데이트하면 그림을 올릴 수 있어요."
        } else {
            "그림을 올리지 못했어요."
        }));
    }
    ensure!(data["icon"].is_object(), "그림을 올리지 못했어요.");
    Ok(data["icon"].to_string())
}

pub(crate) async fn upload_response(
    h: &Transport,
    url: Url,
    body: String,
    files: Vec<Upload>,
) -> Result<reqwest::Response> {
    let mut form = Form::new().text("body", body);
    let mut total = 0;
    for file in files {
        let (part, len) = part(file).await?;
        total += len;
        ensure!(
            total <= 110 * 1024 * 1024,
            "첨부는 한 번에 110 MB까지 가능해요."
        );
        form = form.part("file", part);
    }
    h.send(h.client.post(url).multipart(form), false, 300).await
}

pub(crate) async fn upload(
    h: &Transport,
    url: Url,
    body: String,
    files: Vec<Upload>,
) -> Result<()> {
    let res = upload_response(h, url, body, files).await?;
    ensure!(
        res.status() == 200,
        "첨부 전송 실패 ({})",
        res.status().as_u16()
    );
    Ok(())
}

pub(crate) async fn attachment(url: String, excerpt: bool) -> Result<reqwest::Response> {
    static HTTP: OnceLock<reqwest::Client> = OnceLock::new();
    let url = Url::parse(&url)?;
    validate(&url)?;
    ensure!(
        url.path().starts_with("/v1/files/"),
        "잘못된 첨부 주소예요."
    );
    let client = HTTP.get_or_init(|| client().expect("TLS"));
    let mut req = client
        .get(url)
        .timeout(Duration::from_secs(90))
        .header(modori_protocol::APP_HEADER, "1");
    if excerpt {
        req = req.header("Range", "bytes=0-4095");
    }
    let res = req.send().await.map_err(|e| e.without_url())?;
    ensure!(
        res.status() == 200 || (excerpt && res.status() == 206),
        "첨부를 가져오지 못했어요."
    );
    Ok(res)
}

pub(crate) async fn verify(path: &str, expected: &str) -> Result<()> {
    let mut input = File::open(path).await?;
    let mut digest = Sha256::new();
    let mut buffer = vec![0; 65536];
    loop {
        let n = input.read(&mut buffer).await?;
        if n == 0 {
            break;
        }
        digest.update(&buffer[..n]);
    }
    drop(input);
    if !format!("{:x}", digest.finalize()).eq_ignore_ascii_case(expected) {
        tokio::fs::remove_file(path).await?;
        anyhow::bail!("받은 파일이 올린 파일과 달라요. 다시 받아 주세요.");
    }
    Ok(())
}

/// `appReleases` in branding.json, set only for public builds. Their hub has no app
/// files, so updates come from the newest release of this GitHub repository. Nothing about the device or its
/// hub is sent. The app checks SHA-256 and the system checks the signature.
pub(crate) fn public_releases() -> Option<String> {
    let repository = env!("BRAND_APP_RELEASES");
    (!repository.is_empty()).then(|| format!("https://github.com/{repository}/releases"))
}

async fn public_file(base: &str, name: &str, seconds: u64) -> Result<Option<reqwest::Response>> {
    // GitHub redirects release files to its storage host.
    let response = reqwest::Client::builder()
        .https_only(base.starts_with("https://"))
        .connect_timeout(Duration::from_secs(8))
        .timeout(Duration::from_secs(seconds))
        .build()?
        .get(format!("{base}/{name}"))
        .send()
        .await
        .map_err(|e| e.without_url())?;
    // Nothing is published for this platform yet.
    if response.status() == 404 {
        return Ok(None);
    }
    ensure!(
        response.status() == 200,
        "GitHub 오류 {}",
        response.status().as_u16()
    );
    Ok(Some(response))
}

pub(crate) async fn public_release(base: &str, mac: bool) -> Result<serde_json::Value> {
    let name = if mac {
        "release-macos.json"
    } else {
        "release.json"
    };
    match public_file(&format!("{base}/latest/download"), name, 30).await? {
        Some(response) => Ok(response.json().await.map_err(|e| e.without_url())?),
        None => Ok(serde_json::Value::Null),
    }
}

/// Takes the package of the release the app has read about. The newest one may
/// have changed since, and its package would not match the SHA-256 the app holds.
pub(crate) async fn public_download(
    base: &str,
    version: &str,
    mac: bool,
    path: &str,
    progress: impl Fn(i64, Option<i64>) -> Result<()>,
) -> Result<()> {
    let name = if mac {
        "modori-macos.zip"
    } else {
        "modori.apk"
    };
    // The release script names every tag after its version.
    ensure!(
        !version.is_empty() && version.split('.').all(|n| n.parse::<u32>().is_ok()),
        "버전 정보가 올바르지 않아요."
    );
    let response = public_file(&format!("{base}/download/v{version}"), name, 600)
        .await?
        .ok_or_else(|| anyhow::anyhow!("설치 파일이 아직 없어요."))?;
    save(response, path, progress).await
}

pub(crate) async fn download(
    h: &Transport,
    version: &str,
    path: &str,
    progress: impl Fn(i64, Option<i64>) -> Result<()>,
) -> Result<()> {
    if let Some(base) = public_releases() {
        return public_download(&base, version, h.mac, path, progress).await;
    }
    let url = h.url(&["app", if h.mac { "macos" } else { "apk" }])?;
    let response = h
        .send(
            h.client.get(url).timeout(Duration::from_secs(120)),
            true,
            120,
        )
        .await?;
    ensure!(
        response.status() == 200,
        "허브 오류 {}",
        response.status().as_u16()
    );
    save(response, path, progress).await
}

async fn save(
    mut response: reqwest::Response,
    path: &str,
    progress: impl Fn(i64, Option<i64>) -> Result<()>,
) -> Result<()> {
    let total = response.content_length().map(|n| n as i64);
    let mut file = File::create(path).await?;
    let mut n = 0;
    while let Some(chunk) = response.chunk().await.map_err(|e| e.without_url())? {
        file.write_all(&chunk).await?;
        n += chunk.len() as i64;
        progress(n, total)?;
    }
    file.flush().await?;
    Ok(())
}
