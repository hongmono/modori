use std::fs;

fn main() {
    let path = "../../branding.json";
    println!("cargo:rerun-if-changed={path}");
    let brand: serde_json::Value =
        serde_json::from_slice(&fs::read(path).expect("read branding.json"))
            .expect("parse branding.json");
    // Pass only the public display fields to rustc. In particular, a client
    // defaultHubUrl must never end up in the distributed server executable.
    for (field, var) in [
        ("slug", "BRAND_SLUG"),
        ("name", "BRAND_NAME"),
        ("nameEn", "BRAND_NAME_EN"),
        ("color", "BRAND_COLOR"),
        ("hubReleases", "BRAND_HUB_RELEASES"),
        ("hubUpdateKey", "BRAND_HUB_UPDATE_KEY"),
        ("pushRelay", "BRAND_PUSH_RELAY"),
    ] {
        let mut value = brand[field].as_str().unwrap_or_default();
        if field == "pushRelay" {
            value = value.trim_end_matches('/');
        }
        let ok = match field {
            "slug" => {
                value.starts_with(|c: char| c.is_ascii_lowercase())
                    && value
                        .bytes()
                        .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
            }
            "nameEn" => {
                value.starts_with(|c: char| c.is_ascii_alphabetic())
                    && value.len() <= 60
                    && value
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b' '))
            }
            "color" => {
                value.len() == 7
                    && value.starts_with('#')
                    && value[1..].bytes().all(|b| b.is_ascii_hexdigit())
            }
            // Both empty: this hub never looks for updates.
            "hubReleases" => {
                value.is_empty()
                    || (value.split('/').count() == 2
                        && value.split('/').all(|part| {
                            !part.is_empty()
                                && part.bytes().all(|b| {
                                    b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.')
                                })
                        }))
            }
            "hubUpdateKey" => {
                value.is_empty() == brand["hubReleases"].as_str().unwrap_or_default().is_empty()
                    && (value.is_empty()
                        || (value.len() == 44
                            && value.bytes().all(|b| {
                                b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'=')
                            })))
            }
            // Empty: phones are never woken from here.
            "pushRelay" => {
                value.is_empty()
                    || value.strip_prefix("https://").is_some_and(|host| {
                        !host.is_empty()
                            && host.bytes().all(|b| {
                                b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b':')
                            })
                    })
            }
            _ => (1..=60).contains(&value.chars().count()) && !value.contains(['"', '\\']),
        };
        assert!(
            ok && !value.chars().any(char::is_control) && value.trim() == value,
            "invalid branding.json field {field}"
        );
        println!("cargo:rustc-env={var}={value}");
    }
}
