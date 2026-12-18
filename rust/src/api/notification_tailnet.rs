//! Notification prefs and tailnet settings decisions.
//!
//! Dart keeps SharedPreferences, the credential store, JSON maps,
//! Uri parsing and the original logic as fallback. Auth keys never
//! cross into Rust; only non-secret shape decisions move.

/// 1 when a notification kind may post: master switch and kind on.
#[flutter_rust_bridge::frb(sync)]
pub fn notif_kind_enabled_code(enabled: bool, kind_on: bool) -> i32 {
    if enabled && kind_on {
        1
    } else {
        0
    }
}

/// Windows completion sound index by stored name; unknown or empty
/// falls back to system (0), matching the Dart firstOrNull chain.
#[flutter_rust_bridge::frb(sync)]
pub fn notif_sound_index(name: String) -> i32 {
    match name.as_str() {
        "mail" => 1,
        "reminder" => 2,
        "silent" => 3,
        _ => 0,
    }
}

/// Stored bool field: 1 true, 0 false, -1 absent or non-bool so the
/// caller applies its own default (enabled defaults true, the
/// share/mute flags default false, ephemeral defaults true).
#[flutter_rust_bridge::frb(sync)]
pub fn stored_bool_code(is_bool: bool, value: bool) -> i32 {
    if !is_bool {
        -1
    } else if value {
        1
    } else {
        0
    }
}

/// Per-kind stored values in enum order. `present` marks entries
/// whose stored value was a bool; absent kinds keep the default
/// (on). Ragged inputs decline with [-1].
#[flutter_rust_bridge::frb(sync)]
pub fn notif_kinds_plan(present: Vec<i32>, values: Vec<i32>) -> Vec<i32> {
    if present.len() != values.len() {
        return vec![-1];
    }
    present
        .iter()
        .zip(values.iter())
        .map(|(p, v)| if *p == 1 { *v } else { 1 })
        .collect()
}

/// 1 when a tailnet hostname is a valid DNS label:
/// ^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_hostname_code(hostname: String) -> i32 {
    let bytes = hostname.as_bytes();
    if bytes.is_empty() || bytes.len() > 63 {
        return 0;
    }
    let alnum = |b: u8| b.is_ascii_lowercase() || b.is_ascii_digit();
    if !alnum(bytes[0]) || !alnum(bytes[bytes.len() - 1]) {
        return 0;
    }
    if bytes.iter().all(|b| alnum(*b) || *b == b'-') {
        1
    } else {
        0
    }
}

/// 1 when a parsed control URL is acceptable. Dart parses the Uri
/// and passes the parts; empty URL is handled by the caller.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_control_url_code(
    scheme: String,
    host: String,
    user_info: String,
    has_query: bool,
    has_fragment: bool,
) -> i32 {
    if scheme == "https"
        && !host.is_empty()
        && user_info.is_empty()
        && !has_query
        && !has_fragment
    {
        1
    } else {
        0
    }
}

/// Masked auth-key display: fixed bullets when a key exists.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_masked_key(has_auth_key: bool) -> String {
    if has_auth_key {
        "••••••••••••".to_string()
    } else {
        String::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn notification_tailnet_decisions() {
        assert_eq!(notif_kind_enabled_code(true, true), 1);
        assert_eq!(notif_kind_enabled_code(false, true), 0);
        assert_eq!(notif_kind_enabled_code(true, false), 0);
        assert_eq!(notif_sound_index("system".into()), 0);
        assert_eq!(notif_sound_index("mail".into()), 1);
        assert_eq!(notif_sound_index("reminder".into()), 2);
        assert_eq!(notif_sound_index("silent".into()), 3);
        assert_eq!(notif_sound_index("bogus".into()), 0);
        assert_eq!(notif_sound_index(String::new()), 0);
        assert_eq!(stored_bool_code(true, true), 1);
        assert_eq!(stored_bool_code(true, false), 0);
        assert_eq!(stored_bool_code(false, true), -1);
        assert_eq!(
            notif_kinds_plan(vec![1, 0, 1], vec![0, 0, 1]),
            vec![0, 1, 1]
        );
        assert_eq!(notif_kinds_plan(vec![1], vec![]), vec![-1]);
        assert_eq!(tailnet_hostname_code("ares-android".into()), 1);
        assert_eq!(tailnet_hostname_code("a".into()), 1);
        assert_eq!(tailnet_hostname_code("-bad".into()), 0);
        assert_eq!(tailnet_hostname_code("bad-".into()), 0);
        assert_eq!(tailnet_hostname_code("Bad".into()), 0);
        assert_eq!(tailnet_hostname_code("a_b".into()), 0);
        assert_eq!(tailnet_hostname_code(String::new()), 0);
        assert_eq!(tailnet_hostname_code("a".repeat(63)), 1);
        assert_eq!(tailnet_hostname_code("a".repeat(64)), 0);
        assert_eq!(
            tailnet_control_url_code(
                "https".into(),
                "example.com".into(),
                String::new(),
                false,
                false
            ),
            1
        );
        assert_eq!(
            tailnet_control_url_code(
                "http".into(),
                "example.com".into(),
                String::new(),
                false,
                false
            ),
            0
        );
        assert_eq!(
            tailnet_control_url_code(
                "ftp".into(),
                "example.com".into(),
                String::new(),
                false,
                false
            ),
            0
        );
        assert_eq!(
            tailnet_control_url_code(
                "https".into(),
                String::new(),
                String::new(),
                false,
                false
            ),
            0
        );
        assert_eq!(
            tailnet_control_url_code(
                "https".into(),
                "example.com".into(),
                "user".into(),
                false,
                false
            ),
            0
        );
        assert_eq!(
            tailnet_control_url_code(
                "https".into(),
                "example.com".into(),
                String::new(),
                true,
                false
            ),
            0
        );
        assert_eq!(tailnet_masked_key(true), "••••••••••••");
        assert_eq!(tailnet_masked_key(false), "");
    }
}
