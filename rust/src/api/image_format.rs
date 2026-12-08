//! Attachment image format detection from head bytes.
//!
//! File IO, sanitization and the Dart original stay in
//! Dart as fallback. Only the magic-byte decision moves.

/// Format code from the first bytes of a file:
/// 0 jpeg, 1 png, 2 webp, -1 unknown. The caller
/// passes at most the first 12 bytes plus the true
/// file length, matching the Dart length guards.
#[flutter_rust_bridge::frb(sync)]
pub fn image_format_code(head: Vec<u8>, file_length: i32) -> i32 {
    let len = file_length.max(0) as usize;
    let b = |i: usize| head.get(i).copied().unwrap_or(0);
    if len >= 3 && b(0) == 0xff && b(1) == 0xd8 && b(2) == 0xff {
        return 0;
    }
    if len >= 8
        && b(0) == 0x89
        && b(1) == 0x50
        && b(2) == 0x4e
        && b(3) == 0x47
        && b(4) == 0x0d
        && b(5) == 0x0a
        && b(6) == 0x1a
        && b(7) == 0x0a
    {
        return 1;
    }
    if len >= 12
        && b(0) == 0x52
        && b(1) == 0x49
        && b(2) == 0x46
        && b(3) == 0x46
        && b(8) == 0x57
        && b(9) == 0x45
        && b(10) == 0x42
        && b(11) == 0x50
    {
        return 2;
    }
    -1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn image_format_matches_dart() {
        assert_eq!(image_format_code(vec![0xff, 0xd8, 0xff], 3), 0);
        assert_eq!(image_format_code(vec![0xff, 0xd8], 2), -1);
        assert_eq!(
            image_format_code(
                vec![0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
                100
            ),
            1
        );
        let mut webp = b"RIFF\0\0\0\0WEBP".to_vec();
        assert_eq!(image_format_code(webp.clone(), 12), 2);
        webp[11] = b'Q';
        assert_eq!(image_format_code(webp, 12), -1);
        assert_eq!(image_format_code(vec![], 0), -1);
    }
}
