//! Attachment draft tile decisions from
//! `lib/core/widgets/attachment_draft_tile.dart`.
//!
//! Widget tree, l10n text, file name/path and callbacks stay Dart;
//! only the status code, flags and counts cross. Status codes are
//! encoded by an explicit Dart switch: ready 0, uploading 1,
//! attached 2, failed 3. Unknown codes decline with -1.

fn valid_status(status_code: i64) -> bool {
    (0..=3).contains(&status_code)
}

/// Status label: the status code itself, validated.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_status_label_code(status_code: i64) -> i64 {
    if valid_status(status_code) {
        status_code
    } else {
        -1
    }
}

/// Subtitle: 1 = upload-failed retry text, 0 = size plus status.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_subtitle_code(status_code: i64) -> i64 {
    if !valid_status(status_code) {
        -1
    } else if status_code == 3 {
        1
    } else {
        0
    }
}

/// Leading widget: 0 spinner (uploading), 1 check (attached),
/// 2 error (failed), 3 image thumbnail (ready image),
/// 4 document icon (ready non-image).
#[flutter_rust_bridge::frb(sync)]
pub fn adt_leading_code(status_code: i64, is_image: bool) -> i64 {
    match status_code {
        1 => 0,
        2 => 1,
        3 => 2,
        0 => {
            if is_image {
                3
            } else {
                4
            }
        }
        _ => -1,
    }
}

/// Trailing action: 0 retry enabled, 1 retry disabled,
/// 2 remove enabled, 3 remove disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_trailing_action_code(status_code: i64, busy: bool) -> i64 {
    if !valid_status(status_code) {
        -1
    } else if status_code == 3 {
        if busy {
            1
        } else {
            0
        }
    } else if busy {
        3
    } else {
        2
    }
}

/// Move buttons bitmask: bit 0 previous enabled, bit 1 next
/// enabled. Previous is disabled while busy or at index 0; next
/// while busy or at the last index. Impossible counts decline.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_move_mask(busy: bool, index: i64, total: i64) -> i64 {
    if index < 0 || total < 0 {
        return -1;
    }
    let mut mask = 0;
    if !busy && index != 0 {
        mask |= 1;
    }
    if !busy && index != total - 1 {
        mask |= 2;
    }
    mask
}

/// Size unit: 0 bytes, 1 KiB, 2 MiB. Negative lengths keep the
/// original Dart behaviour and land in bytes.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_size_unit_code(byte_length: i64) -> i64 {
    if byte_length < 1024 {
        0
    } else if byte_length < 1024 * 1024 {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adt_codes() {
        for code in 0..=3 {
            assert_eq!(adt_status_label_code(code), code);
        }
        assert_eq!(adt_status_label_code(4), -1);
        assert_eq!(adt_status_label_code(-1), -1);

        assert_eq!(adt_subtitle_code(3), 1);
        assert_eq!(adt_subtitle_code(0), 0);
        assert_eq!(adt_subtitle_code(2), 0);
        assert_eq!(adt_subtitle_code(9), -1);

        assert_eq!(adt_leading_code(1, true), 0);
        assert_eq!(adt_leading_code(1, false), 0);
        assert_eq!(adt_leading_code(2, true), 1);
        assert_eq!(adt_leading_code(3, false), 2);
        assert_eq!(adt_leading_code(0, true), 3);
        assert_eq!(adt_leading_code(0, false), 4);
        assert_eq!(adt_leading_code(4, true), -1);

        assert_eq!(adt_trailing_action_code(3, false), 0);
        assert_eq!(adt_trailing_action_code(3, true), 1);
        assert_eq!(adt_trailing_action_code(0, false), 2);
        assert_eq!(adt_trailing_action_code(2, true), 3);
        assert_eq!(adt_trailing_action_code(-1, false), -1);

        // Edges: first of many, middle, last, single, busy.
        assert_eq!(adt_move_mask(false, 0, 3), 2);
        assert_eq!(adt_move_mask(false, 1, 3), 3);
        assert_eq!(adt_move_mask(false, 2, 3), 1);
        assert_eq!(adt_move_mask(false, 0, 1), 0);
        assert_eq!(adt_move_mask(true, 1, 3), 0);
        // Out-of-range index keeps the original formula.
        assert_eq!(adt_move_mask(false, 5, 3), 3);
        assert_eq!(adt_move_mask(false, 0, 0), 2);
        assert_eq!(adt_move_mask(false, -1, 3), -1);
        assert_eq!(adt_move_mask(false, 0, -1), -1);

        assert_eq!(adt_size_unit_code(0), 0);
        assert_eq!(adt_size_unit_code(1023), 0);
        assert_eq!(adt_size_unit_code(1024), 1);
        assert_eq!(adt_size_unit_code(1024 * 1024 - 1), 1);
        assert_eq!(adt_size_unit_code(1024 * 1024), 2);
        assert_eq!(adt_size_unit_code(-5), 0);
    }
}
