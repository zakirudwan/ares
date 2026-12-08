//! Provider OAuth id, URL and session-duration plans.
//!
//! Uri parsing, payload maps and Dart originals stay in Dart.

fn valid_token(value: &str, max: usize) -> bool {
    !value.is_empty()
        && value.len() <= max
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// Provider id shape, same character class and bound as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_valid_id(value: String) -> bool {
    valid_token(&value, 128)
}

/// Session id shape, same character class and bound as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_valid_session_id(value: String) -> bool {
    valid_token(&value, 256)
}

/// 1 usable CLI command, 0 not, -1 decline non-ASCII length semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_cli_command_code(value: String) -> i32 {
    if !value.is_ascii() {
        return -1;
    }
    if value.is_empty()
        || value.len() > 512
        || value.bytes().any(|b| b < 32 || b == 127)
    {
        0
    } else {
        1
    }
}

/// 1 accept URL, 0 reject, -1 decline non-ASCII scheme or host.
/// Dart parses the Uri and reports its parts; no normalization here.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn oauth_url_code(
    allow_http_loopback: bool,
    value_len: i32,
    has_bad_chars: bool,
    parsed: bool,
    scheme: String,
    host: String,
    has_authority: bool,
    user_info_empty: bool,
    has_fragment: bool,
    has_port: bool,
    port: i32,
) -> i32 {
    if !scheme.is_ascii() || !host.is_ascii() {
        return -1;
    }
    if value_len > 16384 || has_bad_chars || !parsed {
        return 0;
    }
    if !has_authority || host.is_empty() || !user_info_empty || has_fragment {
        return 0;
    }
    let loopback = matches!(
        host.to_ascii_lowercase().as_str(),
        "localhost" | "127.0.0.1" | "::1"
    );
    if scheme == "http" {
        return if allow_http_loopback && loopback { 1 } else { 0 };
    }
    if scheme != "https" || (has_port && port != 443 && !loopback) {
        return 0;
    }
    1
}

/// Lifetime and poll milliseconds, empty when either value is unusable.
/// Lifetime clamps to the host fifteen-minute TTL like Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_session_ms(expires: f64, interval: f64) -> Vec<i64> {
    if !expires.is_finite() || expires <= 0.0 || !interval.is_finite() || interval <= 0.0 {
        return Vec::new();
    }
    vec![
        (expires.clamp(0.0, 900.0) * 1000.0).ceil() as i64,
        (interval * 1000.0).ceil() as i64,
    ]
}

/// 1 usable account email shape, 0 not, -1 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_account_email_code(provider_id: String, value: String) -> i32 {
    if !value.is_ascii() {
        return -1;
    }
    if provider_id != "nous"
        || value.is_empty()
        || value.len() > 320
        || value.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r'))
            != value
        || value.bytes().any(|b| b < 32 || b == 127)
    {
        0
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oauth_matches_dart() {
        assert!(oauth_valid_id("nous-1_x".into()));
        assert!(!oauth_valid_id("".into()));
        assert!(!oauth_valid_id("a b".into()));
        assert!(oauth_valid_session_id("s".repeat(256)));
        assert!(!oauth_valid_session_id("s".repeat(257)));
        assert_eq!(oauth_cli_command_code("hermes login".into()), 1);
        assert_eq!(oauth_cli_command_code("bad\ncmd".into()), 0);
        assert_eq!(oauth_cli_command_code("café".into()), -1);
        let url = |allow: bool, scheme: &str, host: &str, port: i32| {
            oauth_url_code(
                allow, 20, false, true, scheme.into(), host.into(),
                true, true, false, port > 0, port,
            )
        };
        assert_eq!(url(false, "https", "example.com", 0), 1);
        assert_eq!(url(false, "https", "example.com", 8443), 0);
        assert_eq!(url(false, "https", "localhost", 8443), 1);
        assert_eq!(url(true, "http", "127.0.0.1", 8080), 1);
        assert_eq!(url(false, "http", "127.0.0.1", 8080), 0);
        assert_eq!(url(true, "http", "example.com", 0), 0);
        assert_eq!(oauth_session_ms(1200.0, 2.5), vec![900_000, 2500]);
        assert_eq!(oauth_session_ms(0.0, 1.0), Vec::<i64>::new());
        assert_eq!(
            oauth_account_email_code("nous".into(), "a@b.c".into()),
            1
        );
        assert_eq!(
            oauth_account_email_code("other".into(), "a@b.c".into()),
            0
        );
    }
}
