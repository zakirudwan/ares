//! Screen-capture and desktop-integration decisions. Dart keeps channels,
//! files, widgets, objects and originals as fallback.

/// CapturePermission index: granted 0, denied 1, prompt 2, notRequired 3.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_permission_index(permission: String) -> i32 {
    match permission.as_str() {
        "granted" => 0,
        "denied" => 1,
        "prompt" => 2,
        _ => 3,
    }
}

/// 1 when supported and permission granted/notRequired.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_ready_code(supported: bool, permission: i32) -> i32 {
    i32::from(supported && matches!(permission, 0 | 3))
}

/// CaptureFailure index from a platform error code.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_failure_index(code: String) -> i32 {
    match code.as_str() {
        "permission-denied" => 0,
        "cancelled" => 1,
        "unsupported" => 2,
        _ => 3,
    }
}

/// 1 when the path ends in .png (ASCII case-insensitive); -1 decline
/// non-ASCII so Dart toLowerCase stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_png_name_code(path: String) -> i32 {
    if !path.is_ascii() {
        return -1;
    }
    i32::from(path.to_ascii_lowercase().ends_with(".png"))
}

/// 1 when length is within (0, 25 MiB].
#[flutter_rust_bridge::frb(sync)]
pub fn capture_length_code(length: f64) -> i32 {
    i32::from(length > 0.0 && length <= 25.0 * 1024.0 * 1024.0)
}

/// 1 when the head bytes are the PNG signature.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_signature_code(head: Vec<u8>) -> i32 {
    const SIG: [u8; 8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    i32::from(head.len() >= 8 && head[..8] == SIG)
}

/// Flow: 0 unavailable, 1 request permission, 2 permission dialog, 3 capture.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_flow_code(supported: bool, permission: i32, requested: bool) -> i32 {
    if !supported {
        return 0;
    }
    if permission == 2 && !requested {
        return 1;
    }
    if capture_ready_code(supported, permission) == 0 {
        return 2;
    }
    3
}

/// Result handling: 0 silent, 1 permission dialog, 2 unavailable, 3 failed,
/// 4 attach. failure -1 means a file is present.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_result_code(failure: i32) -> i32 {
    match failure {
        -1 => 4,
        1 => 0,
        0 => 1,
        2 => 2,
        _ => 3,
    }
}

/// Screenshot display name from an ISO stamp: ':' and '.' become '-',
/// 'T' becomes ' '. Decline non-ASCII with empty string.
#[flutter_rust_bridge::frb(sync)]
pub fn capture_display_name(iso: String) -> String {
    if !iso.is_ascii() {
        return String::new();
    }
    let stamp: String = iso
        .chars()
        .map(|c| match c {
            ':' | '.' => '-',
            'T' => ' ',
            other => other,
        })
        .collect();
    format!("Screenshot {stamp}.png")
}

/// 1 when start/open/quick-entry may proceed (not disposed).
#[flutter_rust_bridge::frb(sync)]
pub fn integration_live_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Tray action handling: action index passes through when live, else -1.
#[flutter_rust_bridge::frb(sync)]
pub fn integration_tray_code(disposed: bool, action: i32) -> i32 {
    if disposed {
        -1
    } else {
        action
    }
}

/// Prefill routing: 0 ignore (disposed), 1 plain link, 2 owner link,
/// 3 plain link because owner connection is gone.
#[flutter_rust_bridge::frb(sync)]
pub fn integration_prefill_code(
    disposed: bool,
    has_owner: bool,
    has_connections: bool,
    owner_found: bool,
) -> i32 {
    if disposed {
        return 0;
    }
    if !has_owner {
        return 1;
    }
    if has_connections && !owner_found {
        return 3;
    }
    2
}

/// 1 when dispose should run (first time only).
#[flutter_rust_bridge::frb(sync)]
pub fn integration_dispose_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Strings source: 0 custom, 1 chosen locale, 2 notification strings.
#[flutter_rust_bridge::frb(sync)]
pub fn integration_strings_code(has_custom: bool, chosen_supported: bool) -> i32 {
    if has_custom {
        0
    } else if chosen_supported {
        1
    } else {
        2
    }
}

/// 1 when the spawned child needs foreground allowance (Windows = 5).
#[flutter_rust_bridge::frb(sync)]
pub fn integration_foreground_code(platform: i32) -> i32 {
    i32::from(platform == 5)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn capture_decisions() {
        assert_eq!(capture_permission_index("prompt".into()), 2);
        assert_eq!(capture_permission_index("x".into()), 3);
        assert_eq!(capture_ready_code(true, 0), 1);
        assert_eq!(capture_ready_code(true, 1), 0);
        assert_eq!(capture_failure_index("cancelled".into()), 1);
        assert_eq!(capture_png_name_code("a.PNG".into()), 1);
        assert_eq!(capture_png_name_code("é.png".into()), -1);
        assert_eq!(capture_length_code(0.0), 0);
        assert_eq!(capture_signature_code(vec![0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), 1);
        assert_eq!(capture_flow_code(true, 2, false), 1);
        assert_eq!(capture_flow_code(true, 2, true), 2);
        assert_eq!(capture_result_code(-1), 4);
        assert_eq!(
            capture_display_name("2026-12-09T02:37:16.123".into()),
            "Screenshot 2026-12-09 02-37-16-123.png"
        );
    }

    #[test]
    fn integration_decisions() {
        assert_eq!(integration_live_code(false), 1);
        assert_eq!(integration_tray_code(true, 3), -1);
        assert_eq!(integration_prefill_code(false, true, true, false), 3);
        assert_eq!(integration_prefill_code(false, true, false, false), 2);
        assert_eq!(integration_strings_code(false, true), 1);
        assert_eq!(integration_foreground_code(5), 1);
    }
}
