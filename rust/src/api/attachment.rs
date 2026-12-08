//! Attachment kind predicates from `lib/core/utils/attachment_types.dart`.
//!
//! Dart keeps the original extension sets as fallback when the native
//! library is unavailable. Non-ASCII extensions decline (-1) so Dart
//! keeps Unicode `toLowerCase` semantics.

/// Kind code for an extension: -1 decline, 0 other, 1 image,
/// 2 image asset only (svg), 3 audio, 4 video.
#[flutter_rust_bridge::frb(sync)]
pub fn attachment_kind_code(extension: String) -> i32 {
    if !extension.is_ascii() {
        return -1;
    }
    let ext = extension.to_ascii_lowercase();
    match ext.as_str() {
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "tif" | "tiff" | "avif" | "heic" => 1,
        "svg" => 2,
        "mp3" | "m2a" | "aac" | "aif" | "aiff" | "caf" | "wma" | "wav" | "ogg" | "opus"
        | "m4a" | "flac" => 3,
        "mp4" | "m4v" | "mov" | "webm" | "mkv" | "avi" | "3gp" | "3gpp" | "3g2" | "mpeg"
        | "mpg" | "mpe" | "m2v" | "mts" | "m2ts" | "ogv" | "flv" | "f4v" => 4,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kinds_match_dart_sets() {
        assert_eq!(attachment_kind_code("PNG".into()), 1);
        assert_eq!(attachment_kind_code("heic".into()), 1);
        assert_eq!(attachment_kind_code("SVG".into()), 2);
        assert_eq!(attachment_kind_code("flac".into()), 3);
        assert_eq!(attachment_kind_code("m2ts".into()), 4);
        assert_eq!(attachment_kind_code("txt".into()), 0);
        assert_eq!(attachment_kind_code("".into()), 0);
        assert_eq!(attachment_kind_code("pñg".into()), -1);
    }
}
