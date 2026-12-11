//! Provider OAuth id, CLI-command and URL decisions, flag/code/count
//! only. Ids, commands, scheme/host text, Uri parsing and the Dart
//! originals stay in Dart; no id, host or email ever enters Rust.

fn token_code(length: i32, all_token_chars: bool, max: i32) -> i32 {
    if length < 0 || (length > max && all_token_chars) {
        return -1; // decline: impossible per the Dart length guard
    }
    i32::from((1..=max).contains(&length) && all_token_chars)
}

/// 1 usable provider id, 0 not, -1 decline impossible flags. Dart
/// guards the character-class check behind the length bound.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_valid_id_code(length: i32, all_token_chars: bool) -> i32 {
    token_code(length, all_token_chars, 128)
}

/// 1 usable session id, 0 not, -1 decline impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_valid_session_id_code(length: i32, all_token_chars: bool) -> i32 {
    token_code(length, all_token_chars, 256)
}

/// 1 usable CLI command, 0 not, -1 decline impossible flags. Dart
/// guards the control-character check behind the length bound, so
/// has_control outside 1..=512 cannot occur.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_cli_command_code(length: i32, has_control: bool) -> i32 {
    if length < 0 || (!(1..=512).contains(&length) && has_control) {
        return -1;
    }
    i32::from((1..=512).contains(&length) && !has_control)
}

/// 1 accept URL, 0 reject, -1 decline impossible flags. Dart parses
/// the Uri and reports equality flags only; value_len -1 means the
/// caller variant has no length limit. A default scheme port with
/// has_port false is normal Dart Uri behavior, never declined.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn oauth_url_code(
    allow_http_loopback: bool,
    value_len: i32,
    has_bad_chars: bool,
    parsed: bool,
    scheme_is_http: bool,
    scheme_is_https: bool,
    host_empty: bool,
    host_is_loopback: bool,
    has_authority: bool,
    user_info_empty: bool,
    has_fragment: bool,
    has_port: bool,
    port: i32,
) -> i32 {
    if value_len < -1
        || port < 0
        || (scheme_is_http && scheme_is_https)
        || (host_is_loopback && host_empty)
        || (!parsed
            && (scheme_is_http
                || scheme_is_https
                || !host_empty
                || host_is_loopback
                || has_authority
                || user_info_empty
                || has_fragment
                || has_port
                || port != 0))
        || (parsed && !has_authority && (has_port || !user_info_empty))
    {
        return -1;
    }
    if value_len > 16384 || has_bad_chars || !parsed {
        return 0;
    }
    if !has_authority || host_empty || !user_info_empty || has_fragment {
        return 0;
    }
    if scheme_is_http {
        return i32::from(allow_http_loopback && host_is_loopback);
    }
    if !scheme_is_https || (has_port && port != 443 && !host_is_loopback) {
        return 0;
    }
    1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oauth_matches_dart() {
        assert_eq!(oauth_valid_id_code(8, true), 1);
        assert_eq!(oauth_valid_id_code(0, true), 0);
        assert_eq!(oauth_valid_id_code(3, false), 0);
        assert_eq!(oauth_valid_id_code(128, true), 1);
        assert_eq!(oauth_valid_id_code(129, false), 0);
        assert_eq!(oauth_valid_id_code(129, true), -1);
        assert_eq!(oauth_valid_id_code(-1, false), -1);
        assert_eq!(oauth_valid_session_id_code(256, true), 1);
        assert_eq!(oauth_valid_session_id_code(257, false), 0);
        assert_eq!(oauth_valid_session_id_code(257, true), -1);
        assert_eq!(oauth_cli_command_code(12, false), 1);
        assert_eq!(oauth_cli_command_code(7, true), 0);
        assert_eq!(oauth_cli_command_code(0, false), 0);
        assert_eq!(oauth_cli_command_code(512, false), 1);
        assert_eq!(oauth_cli_command_code(513, false), 0);
        assert_eq!(oauth_cli_command_code(513, true), -1);
        assert_eq!(oauth_cli_command_code(-1, false), -1);
        // scheme: 0 other, 1 http, 2 https.
        let url = |allow: bool, scheme: i32, loopback: bool, port: i32| {
            oauth_url_code(
                allow,
                20,
                false,
                true,
                scheme == 1,
                scheme == 2,
                false,
                loopback,
                true,
                true,
                false,
                port > 0,
                port,
            )
        };
        assert_eq!(url(false, 2, false, 0), 1);
        assert_eq!(url(false, 2, false, 8443), 0);
        assert_eq!(url(false, 2, true, 8443), 1);
        assert_eq!(url(false, 2, false, 443), 1);
        assert_eq!(url(true, 1, true, 8080), 1);
        assert_eq!(url(false, 1, true, 8080), 0);
        assert_eq!(url(true, 1, false, 0), 0);
        assert_eq!(url(true, 0, true, 0), 0);
        // No-length-limit variant passes value_len -1, even past 16384.
        assert_eq!(
            oauth_url_code(
                false, -1, false, true, false, true, false, false, true,
                true, false, false, 0,
            ),
            1
        );
        assert_eq!(
            oauth_url_code(
                true, 16385, false, true, false, true, false, false, true,
                true, false, false, 0,
            ),
            0
        );
        // Default port without has_port is normal, not a decline.
        assert_eq!(
            oauth_url_code(
                false, 20, false, true, false, true, false, false, true,
                true, false, false, 443,
            ),
            1
        );
        // Impossible flag combinations decline.
        assert_eq!(
            oauth_url_code(
                true, 20, false, true, true, true, false, true, true,
                true, false, false, 0,
            ),
            -1
        );
        assert_eq!(
            oauth_url_code(
                true, 20, false, false, false, true, true, false, false,
                false, false, false, 0,
            ),
            -1
        );
        assert_eq!(
            oauth_url_code(
                true, 20, false, true, false, true, true, true, true,
                true, false, false, 0,
            ),
            -1
        );
    }
}
