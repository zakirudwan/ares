//! Attachment draft tile decisions from
//! `lib/core/widgets/attachment_draft_tile.dart`.
//!
//! Widget tree, l10n text, file name/path and callbacks stay Dart;
//! only the status code, flags and counts cross. Status codes are
//! encoded by an explicit Dart switch: ready 0, uploading 1,
//! attached 2, failed 3. Unknown codes decline with -1.

/// Leading widget: 0 spinner (uploading), 1 check (attached),
/// 2 error (failed), 3 image thumbnail (ready image),
/// 4 document icon (ready non-image). The caller only evaluates
/// the image flag for the ready status, as the original guard did.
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

/// Trailing buttons bitmask, computed once per build: bit 1
/// previous enabled, bit 2 next enabled, bit 4 third button is
/// retry (failed) instead of remove, bit 8 third button enabled.
/// Impossible positions decline so the Dart fallback reproduces
/// the original unvalidated formula exactly.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_trailing_mask(busy: bool, index: i64, total: i64, status_code: i64) -> i64 {
    if !(0..total).contains(&index) || !(0..=3).contains(&status_code) {
        return -1;
    }
    let mut mask = 0;
    if !busy && index != 0 {
        mask |= 1;
    }
    if !busy && index != total - 1 {
        mask |= 2;
    }
    if status_code == 3 {
        mask |= 4;
    }
    if !busy {
        mask |= 8;
    }
    mask
}

/// File size packed as tenths * 4 + unit (0 bytes, 1 KiB, 2 MiB),
/// half-up like Dart toStringAsFixed(1) at the verified ties.
/// Negative or beyond-exact-double counts decline to the Dart
/// original.
#[flutter_rust_bridge::frb(sync)]
pub fn adt_size_code(bytes: i64) -> i64 {
    if !(0..=(1i64 << 53)).contains(&bytes) {
        return -1;
    }
    if bytes < 1024 {
        return match bytes.checked_mul(4) {
            Some(v) => v,
            None => -1,
        };
    }
    let (divisor, unit) = if bytes < 1024 * 1024 {
        (1024i64, 1i64)
    } else {
        (1024 * 1024, 2)
    };
    let tenths = match bytes
        .checked_mul(10)
        .and_then(|v| v.checked_add(divisor / 2))
    {
        Some(v) => v / divisor,
        None => return -1,
    };
    match tenths.checked_mul(4).and_then(|v| v.checked_add(unit)) {
        Some(v) => v,
        None => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adt_codes() {
        assert_eq!(adt_leading_code(1, true), 0);
        assert_eq!(adt_leading_code(1, false), 0);
        assert_eq!(adt_leading_code(2, true), 1);
        assert_eq!(adt_leading_code(3, false), 2);
        assert_eq!(adt_leading_code(0, true), 3);
        assert_eq!(adt_leading_code(0, false), 4);
        assert_eq!(adt_leading_code(4, true), -1);
        assert_eq!(adt_leading_code(-1, false), -1);

        // First, middle, last, single, busy, failed.
        assert_eq!(adt_trailing_mask(false, 0, 3, 0), 2 | 8);
        assert_eq!(adt_trailing_mask(false, 1, 3, 0), 1 | 2 | 8);
        assert_eq!(adt_trailing_mask(false, 2, 3, 0), 1 | 8);
        assert_eq!(adt_trailing_mask(false, 0, 1, 0), 8);
        assert_eq!(adt_trailing_mask(true, 1, 3, 0), 0);
        assert_eq!(adt_trailing_mask(false, 0, 1, 3), 4 | 8);
        // Retry stays visible but disabled while busy.
        assert_eq!(adt_trailing_mask(true, 0, 1, 3), 4);
        // Impossible positions decline to the Dart original.
        assert_eq!(adt_trailing_mask(false, 5, 3, 0), -1);
        assert_eq!(adt_trailing_mask(false, 0, 0, 0), -1);
        assert_eq!(adt_trailing_mask(false, -1, 3, 0), -1);
        assert_eq!(adt_trailing_mask(false, 0, 3, 4), -1);

        // Packed tenths * 4 + unit.
        assert_eq!(adt_size_code(0), 0);
        assert_eq!(adt_size_code(1023), 1023 * 4);
        assert_eq!(adt_size_code(1024), 10 * 4 + 1);
        // Tie 1.25 KiB rounds half-up to 1.3, verified in Dart.
        assert_eq!(adt_size_code(1280), 13 * 4 + 1);
        // No unit promotion after rounding: 1024.0 KiB.
        assert_eq!(adt_size_code(1048575), 10240 * 4 + 1);
        assert_eq!(adt_size_code(1048576), 10 * 4 + 2);
        assert_eq!(adt_size_code(1310720), 13 * 4 + 2);
        assert_eq!(adt_size_code(-5), -1);
        assert_eq!(adt_size_code((1i64 << 53) + 1), -1);
    }
}
