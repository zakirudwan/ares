//! Android user-CA store + attachment PDF decisions. Dart keeps channel,
//! SecurityContext, pdfx, objects and originals as fallback. Certificate
//! bytes and PDF bytes never cross; only lengths/flags/codes.

fn b(v: bool) -> i32 { i32::from(v) }

/// Non-Android load: 1 clear trusted list, 0 keep (stale generation).
#[flutter_rust_bridge::frb(sync)]
pub fn ca_clear_code(generation_current: bool) -> i32 { b(generation_current) }

/// Apply validated list only when generation still current.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_apply_code(generation_current: bool) -> i32 { b(generation_current) }

/// Sanitize loop: 1 break at certificate cap.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_cap_code(validated_len: i32) -> i32 { b(validated_len >= 64) }

/// Skip when duplicate or total budget would be exceeded (checked before
/// the expensive X.509 validation, exactly as Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn ca_skip_code(seen: bool, total_bytes: i32, candidate_len: i32) -> i32 {
    b(seen || total_bytes + candidate_len > 256 * 1024)
}

/// Candidate size gate: 1 reject empty/oversized.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_candidate_reject_code(len: i32) -> i32 { b(len <= 0 || len > 24 * 1024) }

/// PEM byte allowed: printable ASCII, LF, CR, TAB.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_byte_allowed_code(byte: i32) -> i32 {
    b((0x20..=0x7e).contains(&byte) || byte == 0x0a || byte == 0x0d || byte == 0x09)
}

/// PEM shape: 1 reject.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_pem_shape_reject_code(
    starts_begin: bool,
    ends_end: bool,
    text_len: i32,
    body_has_dashes: bool,
    compact_empty: bool,
) -> i32 {
    // BEGIN len 27, END len 25.
    b(!starts_begin || !ends_end || text_len <= 27 + 25 || body_has_dashes || compact_empty)
}

/// DER gate: 1 reject empty/oversized/not SEQUENCE.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_der_reject_code(len: i32, first: i32) -> i32 {
    b(len <= 0 || len > 16 * 1024 || first != 0x30)
}

/// Canonical PEM length gate: 1 reject.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_pem_len_reject_code(len: i32) -> i32 { b(len > 24 * 1024) }

/// PDF supported. platform: TargetPlatform index
/// (android 0, fuchsia 1, iOS 2, linux 3, macOS 4, windows 5).
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_supported_code(is_web: bool, platform: i32) -> i32 {
    b(!is_web && matches!(platform, 0 | 2 | 4 | 5))
}

/// Open size gate: 1 reject.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_open_reject_code(len: i32, max_len: i32) -> i32 {
    b(len <= 0 || len > max_len)
}

/// Native handle: 0 ok, 1 invalid, 2 invalid but close id first.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_handle_code(
    id_is_string: bool,
    id_empty: bool,
    pages_is_int: bool,
    pages: i32,
) -> i32 {
    if id_is_string && !id_empty && pages_is_int && (1..=1000).contains(&pages) {
        0
    } else if id_is_string && !id_empty {
        2
    } else {
        1
    }
}

/// Render gate: 1 refuse closed/out of range.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_render_refuse_code(closed: bool, page: i32, page_count: i32) -> i32 {
    b(closed || page < 0 || page >= page_count)
}

/// Rendered page result: 1 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_result_invalid_code(
    bytes_present: bool,
    bytes_len: i32,
    width_present: bool,
    height_present: bool,
    width: i32,
    height: i32,
) -> i32 {
    b(!bytes_present
        || bytes_len <= 0
        || bytes_len > 16 * 1024 * 1024
        || !width_present
        || !height_present
        || width < 1
        || height < 1
        || width > 2048
        || height > 2048
        || width.saturating_mul(height) > 4 * 1024 * 1024)
}

/// Close: 1 already closed noop.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_close_noop_code(closed: bool) -> i32 { b(closed) }

/// Windows page count: 1 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_windows_pages_invalid_code(pages: i32) -> i32 {
    b(!(1..=1000).contains(&pages))
}

/// Windows source dimensions: 1 invalid (NaN counts, as Dart `!(w > 0)`).
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_windows_dim_invalid_code(width: f64, height: f64) -> i32 {
    b(!(width > 0.0) || !(height > 0.0))
}

fn pdf_scale(width: f64, height: f64) -> f64 {
    let ws = 1536.0 / width;
    let hs = 2048.0 / height;
    if ws < hs { ws } else { hs }
}

/// Windows target width, floor clamped 1..1536.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_target_width(width: f64, height: f64) -> i32 {
    ((width * pdf_scale(width, height)).floor() as i32).clamp(1, 1536)
}

/// Windows target height, floor clamped 1..2048.
#[flutter_rust_bridge::frb(sync)]
pub fn pdf_target_height(width: f64, height: f64) -> i32 {
    ((height * pdf_scale(width, height)).floor() as i32).clamp(1, 2048)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ca_codes() {
        assert_eq!(ca_cap_code(64), 1);
        assert_eq!(ca_skip_code(false, 256 * 1024, 1), 1);
        assert_eq!(ca_byte_allowed_code(0x7f), 0);
        assert_eq!(ca_pem_shape_reject_code(true, true, 100, false, false), 0);
        assert_eq!(ca_der_reject_code(10, 0x30), 0);
        assert_eq!(ca_der_reject_code(10, 0x31), 1);
    }
    #[test]
    fn pdf_codes() {
        assert_eq!(pdf_supported_code(false, 0), 1);
        assert_eq!(pdf_supported_code(false, 3), 0);
        assert_eq!(pdf_supported_code(true, 0), 0);
        assert_eq!(pdf_handle_code(true, false, true, 5), 0);
        assert_eq!(pdf_handle_code(true, false, true, 0), 2);
        assert_eq!(pdf_handle_code(false, true, true, 5), 1);
        assert_eq!(pdf_result_invalid_code(true, 10, true, true, 100, 100), 0);
        assert_eq!(pdf_windows_dim_invalid_code(f64::NAN, 10.0), 1);
        assert_eq!(pdf_target_width(3072.0, 2048.0), 1536);
        assert_eq!(pdf_target_height(3072.0, 2048.0), 1024);
    }
}
