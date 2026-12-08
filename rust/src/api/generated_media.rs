//! Generated-media payload and delivered-reference plans.
//!
//! JSON decoding, Uri parsing and Dart originals stay in Dart.

/// Payload outcome: 2 failed, 1 proceed, 0 empty.
/// success_code: 1 true, 0 false, -1 absent or other.
#[flutter_rust_bridge::frb(sync)]
pub fn generated_media_payload_code(success_code: i32, error_present: bool) -> i32 {
    if success_code == 0 || error_present {
        2
    } else if success_code == 1 {
        1
    } else {
        0
    }
}

/// Delivered image reference: 1 accept, 0 reject, -1 decline non-ASCII.
/// Dart parses the Uri and reports scheme, authority, host and user info,
/// plus the MediaTagRef extension; no normalization happens here.
#[flutter_rust_bridge::frb(sync)]
pub fn generated_media_reference_code(
    path: String,
    scheme: String,
    has_authority: bool,
    host_empty: bool,
    user_info_empty: bool,
    extension: String,
) -> i32 {
    if !path.is_ascii() || !scheme.is_ascii() || !extension.is_ascii() {
        return -1;
    }
    let trimmed = path.trim_matches(|c: char| {
        matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r')
    });
    if path.is_empty()
        || path.len() > 16 * 1024
        || trimmed != path
        || path.bytes().any(|b| b < 0x20 || b == 0x7f)
    {
        return 0;
    }
    if scheme.eq_ignore_ascii_case("https") {
        return if has_authority && !host_empty && user_info_empty {
            1
        } else {
            0
        };
    }
    if path.starts_with("//") {
        return 0;
    }
    let bytes = path.as_bytes();
    let windows_drive = bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'/' || bytes[2] == b'\\');
    let absolute = path.starts_with('/') || path.starts_with("~/") || windows_drive;
    if !absolute {
        return 0;
    }
    if matches!(
        extension.as_str(),
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "tiff" | "svg"
    ) {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn payload_codes() {
        assert_eq!(generated_media_payload_code(0, false), 2);
        assert_eq!(generated_media_payload_code(1, true), 2);
        assert_eq!(generated_media_payload_code(1, false), 1);
        assert_eq!(generated_media_payload_code(-1, false), 0);
    }

    #[test]
    fn reference_codes() {
        let code = |path: &str, scheme: &str, ext: &str| {
            generated_media_reference_code(
                path.into(),
                scheme.into(),
                true,
                false,
                true,
                ext.into(),
            )
        };
        assert_eq!(code("/tmp/a.png", "", "png"), 1);
        assert_eq!(code("~/a.JPG", "", "jpg"), 1);
        assert_eq!(code("C:\\a.webp", "c", "webp"), 1);
        assert_eq!(code("relative/a.png", "", "png"), 0);
        assert_eq!(code("//host/a.png", "", "png"), 0);
        assert_eq!(code("/tmp/a.txt", "", "txt"), 0);
        assert_eq!(code(" /tmp/a.png", "", "png"), 0);
        assert_eq!(code("https://h/a", "https", ""), 1);
        assert_eq!(code("/tmp/\u{e9}.png", "", "png"), -1);
    }
}
