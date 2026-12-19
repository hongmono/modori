//! A C interface to `modori-art` for the iOS widget extension. It draws one SVG at one size
//! and returns PNG bytes. The caller frees them with `modori_art_free`.
use std::{panic, slice};

/// A borrowed byte range from the caller.
#[repr(C)]
pub struct ModoriBytes {
    pub data: *const u8,
    pub len: usize,
}

unsafe fn bytes<'a>(data: *const u8, len: usize) -> &'a [u8] {
    if data.is_null() || len == 0 {
        &[]
    } else {
        // SAFETY: the caller passes a range it owns for the length of the call.
        unsafe { slice::from_raw_parts(data, len) }
    }
}

/// Draws `svg` (UTF-8) at `width` x `height` points times `scale`, with the given font files.
/// Returns null when the SVG is invalid or the size is out of range. Otherwise `*out_len`
/// holds the length of the PNG.
///
/// # Safety
/// Every pointer must be valid for its length, and `fonts` for `font_count` entries.
#[no_mangle]
pub unsafe extern "C" fn modori_art_render(
    svg: *const u8,
    svg_len: usize,
    width: f32,
    height: f32,
    scale: f32,
    fonts: *const ModoriBytes,
    font_count: usize,
    out_len: *mut usize,
) -> *mut u8 {
    if out_len.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: checked above.
    unsafe { *out_len = 0 };
    let Ok(svg) = std::str::from_utf8(unsafe { bytes(svg, svg_len) }) else {
        return std::ptr::null_mut();
    };
    let files: Vec<Vec<u8>> = if fonts.is_null() {
        vec![]
    } else {
        // SAFETY: the caller passes `font_count` entries.
        unsafe { slice::from_raw_parts(fonts, font_count) }
            .iter()
            .map(|f| unsafe { bytes(f.data, f.len) }.to_vec())
            .collect()
    };
    // A panic must not cross into Swift.
    let drawn = panic::catch_unwind(|| {
        let fonts = modori_art::Fonts::new(files);
        modori_art::render(svg, &fonts, width, height, scale)?.png()
    });
    let Ok(Ok(png)) = drawn else {
        return std::ptr::null_mut();
    };
    let png = png.into_boxed_slice();
    // SAFETY: checked above.
    unsafe { *out_len = png.len() };
    Box::into_raw(png) as *mut u8
}

/// Frees what `modori_art_render` returned.
///
/// # Safety
/// `data` and `len` must come from one `modori_art_render` call, and be freed once.
#[no_mangle]
pub unsafe extern "C" fn modori_art_free(data: *mut u8, len: usize) {
    if !data.is_null() {
        // SAFETY: the box was made by `modori_art_render` with this length.
        drop(unsafe { Box::from_raw(slice::from_raw_parts_mut(data, len)) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn render(svg: &str, w: f32, h: f32, scale: f32, fonts: &[&[u8]]) -> Option<Vec<u8>> {
        let list: Vec<ModoriBytes> = fonts
            .iter()
            .map(|f| ModoriBytes {
                data: f.as_ptr(),
                len: f.len(),
            })
            .collect();
        let mut len = 0;
        let out = unsafe {
            modori_art_render(
                svg.as_ptr(),
                svg.len(),
                w,
                h,
                scale,
                list.as_ptr(),
                list.len(),
                &mut len,
            )
        };
        if out.is_null() {
            return None;
        }
        let png = unsafe { slice::from_raw_parts(out, len) }.to_vec();
        unsafe { modori_art_free(out, len) };
        Some(png)
    }
    /// Width and height from the PNG header.
    fn size(png: &[u8]) -> (u32, u32) {
        assert_eq!(&png[1..4], b"PNG");
        let at = |i: usize| u32::from_be_bytes(png[i..i + 4].try_into().unwrap());
        (at(16), at(20))
    }
    const NS: &str = "xmlns=\"http://www.w3.org/2000/svg\"";

    #[test]
    fn draws_a_png_at_the_widget_size() {
        let svg = format!("<svg {NS} viewBox=\"0 0 10 10\" preserveAspectRatio=\"none\"><rect width=\"10\" height=\"10\" fill=\"#d97757\"/></svg>");
        let png = render(&svg, 170.0, 85.5, 3.0, &[]).unwrap();
        assert_eq!(size(&png), (510, 257));
    }
    #[test]
    fn draws_text_with_the_given_fonts() {
        let font: &[u8] = include_bytes!("../../../app/assets/fonts/Pretendard-Bold.otf");
        let svg = format!("<svg {NS} viewBox=\"0 0 100 40\"><text x=\"5\" y=\"30\" font-size=\"24\">거실</text></svg>");
        let with = render(&svg, 100.0, 40.0, 1.0, &[font]).unwrap();
        let without = render(&svg, 100.0, 40.0, 1.0, &[]).unwrap();
        assert_eq!(size(&with), (100, 40));
        // An empty picture compresses to fewer bytes than one with letters.
        assert!(with.len() > without.len());
    }
    #[test]
    fn refuses_bad_input_without_crashing() {
        assert!(render("not svg", 10.0, 10.0, 1.0, &[]).is_none());
        let svg = format!("<svg {NS}/>");
        assert!(render(&svg, 0.0, 10.0, 1.0, &[]).is_none());
        assert!(render(&svg, 5000.0, 10.0, 1.0, &[]).is_none());
        let bad = [0xffu8, 0xfe];
        let mut len = 7;
        let out = unsafe {
            modori_art_render(
                bad.as_ptr(),
                2,
                10.0,
                10.0,
                1.0,
                std::ptr::null(),
                0,
                &mut len,
            )
        };
        assert!(out.is_null());
        assert_eq!(len, 0);
        unsafe { modori_art_free(std::ptr::null_mut(), 0) };
    }
}
