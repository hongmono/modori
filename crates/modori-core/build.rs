use std::fs;

fn main() {
    let path = "../../branding.json";
    println!("cargo:rerun-if-changed={path}");
    let brand: serde_json::Value =
        serde_json::from_slice(&fs::read(path).expect("read branding.json"))
            .expect("parse branding.json");
    let value = brand["appReleases"].as_str().unwrap_or_default();
    let ok = value.is_empty()
        || (value.split('/').count() == 2
            && value.split('/').all(|part| {
                !part.is_empty()
                    && part
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'))
            }));
    assert!(ok, "invalid branding.json field appReleases");
    println!("cargo:rustc-env=BRAND_APP_RELEASES={value}");
}
