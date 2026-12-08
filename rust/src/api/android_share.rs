//! Android share-intent payload decisions.
//!
//! Dart keeps the method channel, the platform map shape and the
//! original parsing as fallback. Only the trim, validity and
//! image-type decisions move.

fn trim_declines(s: &str) -> bool {
    s.chars()
        .any(|c| !c.is_ascii() && (c.is_whitespace() || c == '\u{feff}'))
}

/// Trimmed share text: [trimmed], empty meaning null in Dart.
/// A single "-1" declines so Dart Unicode trim still applies.
#[flutter_rust_bridge::frb(sync)]
pub fn share_text_plan(raw: String) -> Vec<String> {
    if trim_declines(&raw) {
        return vec!["-1".to_string()];
    }
    vec![raw.trim().to_string()]
}

/// Shared-file plan: [path, name, media_type] trimmed, with the
/// Dart default media type when absent. Empty vec means the file
/// is dropped (blank path or name, or non-positive length).
/// A single "-1" declines to Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn share_file_plan(
    path: String,
    name: String,
    media_type: String,
    has_media_type: bool,
    byte_length: f64,
) -> Vec<String> {
    if trim_declines(&path) || trim_declines(&name) || trim_declines(&media_type) {
        return vec!["-1".to_string()];
    }
    let path = path.trim();
    let name = name.trim();
    if path.is_empty() || name.is_empty() || !(byte_length > 0.0) {
        return Vec::new();
    }
    let media = if has_media_type {
        media_type.trim().to_string()
    } else {
        "application/octet-stream".to_string()
    };
    vec![path.to_string(), name.to_string(), media]
}

/// 1 when the media type is an image type exactly as Dart
/// toLowerCase().startsWith('image/'), 0 otherwise, -1 decline
/// for non-ASCII so Dart Unicode lowercase still applies.
#[flutter_rust_bridge::frb(sync)]
pub fn share_is_image_code(media_type: String) -> i32 {
    if !media_type.is_ascii() {
        return -1;
    }
    if media_type.to_ascii_lowercase().starts_with("image/") {
        1
    } else {
        0
    }
}

/// 1 for the share method names Dart handles, 0 otherwise.
#[flutter_rust_bridge::frb(sync)]
pub fn share_method_code(method: String) -> i32 {
    if method == "sharePayload" || method == "shareText" {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn share_plans() {
        assert_eq!(share_text_plan("  hi  ".into()), vec!["hi"]);
        assert_eq!(share_text_plan("   ".into()), vec![""]);
        assert_eq!(share_text_plan("\u{00a0}hi".into()), vec!["-1"]);
        assert_eq!(
            share_file_plan(" /a.jpg ".into(), " a.jpg ".into(), "".into(), false, 123.0),
            vec!["/a.jpg", "a.jpg", "application/octet-stream"]
        );
        assert_eq!(
            share_file_plan("/a".into(), "a".into(), " image/png ".into(), true, 1.0),
            vec!["/a", "a", "image/png"]
        );
        assert!(share_file_plan(" ".into(), "a".into(), "".into(), false, 1.0).is_empty());
        assert!(share_file_plan("/a".into(), "a".into(), "".into(), false, 0.0).is_empty());
        assert!(share_file_plan("/a".into(), "a".into(), "".into(), false, f64::NAN).is_empty());
        assert_eq!(share_is_image_code("IMAGE/JPEG".into()), 1);
        assert_eq!(share_is_image_code("application/pdf".into()), 0);
        assert_eq!(share_is_image_code("image/é".into()), -1);
        assert_eq!(share_method_code("sharePayload".into()), 1);
        assert_eq!(share_method_code("other".into()), 0);
    }
}
