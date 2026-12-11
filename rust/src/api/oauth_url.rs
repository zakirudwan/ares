//! Provider OAuth id, CLI-command and URL decisions, flag/code/count
//! only. Ids, commands, scheme/host text, Uri parsing and the Dart
//! originals stay in Dart; no id, host or email ever enters Rust.

/// 1 usable token id, 0 not, -1 decline impossible counts. Dart
/// computes the UTF-16 length and the character-class check
/// (`^[a-zA-Z0-9_-]*$`); Rust owns the 1..=max bound (128 provider
/// id, 256 session id).
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_token_code(len: i32, all_valid: bool, max: i32) -> i32 {
    if len < 0 || max <= 0 {
        return -1;
    }
    i32::from(all_valid && (1..=max).contains(&len))
}

/// 1 usable CLI command, 0 not, -1 decline impossible counts. Dart
/// computes the UTF-16 length and the control-character check.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_cli_command_code(len: i32, has_control: bool) -> i32 {
    if len < 0 {
        return -1;
    }
    i32::from((1..=512).contains(&len) && !has_control)
}

/// 1 accept URL, 0 reject, -1 decline unknown scheme code. Dart
/// parses the Uri and reports flags only: scheme_code 0 other,
/// 1 http, 2 https; loopback/host_empty from the parsed host.
/// value_len 0 means the caller variant has no length limit.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn oauth_url_code(
    allow_http_loopback: bool,
    value_len: i32,
    has_bad_chars: bool,
    parsed: bool,
    scheme_code: i32,
    loopback: bool,
    host_empty: bool,
    has_authority: bool,
    user_info_empty: bool,
    has_fragment: bool,
    has_port: bool,
    port: i32,
) -> i32 {
    if !(0..=2).contains(&scheme_code) || value_len < 0 {
        return -1;
    }
    if value_len > 16384 || has_bad_chars || !parsed {
        return 0;
    }
    if !has_authority || host_empty || !user_info_empty || has_fragment {
        return 0;
    }
    if scheme_code == 1 {
        return i32::from(allow_http_loopback && loopback);
    }
    if scheme_code != 2 || (has_port && port != 443 && !loopback) {
        return 0;
    }
    1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oauth_matches_dart() {
        assert_eq!(oauth_token_code(8, true, 128), 1);
        assert_eq!(oauth_token_code(0, true, 128), 0);
        assert_eq!(oauth_token_code(3, false, 128), 0);
        assert_eq!(oauth_token_code(128, true, 128), 1);
        assert_eq!(oauth_token_code(129, true, 128), 0);
        assert_eq!(oauth_token_code(256, true, 256), 1);
        assert_eq!(oauth_token_code(257, true, 256), 0);
        assert_eq!(oauth_token_code(-1, true, 128), -1);
        assert_eq!(oauth_token_code(1, true, 0), -1);
        assert_eq!(oauth_cli_command_code(12, false), 1);
        assert_eq!(oauth_cli_command_code(7, true), 0);
        assert_eq!(oauth_cli_command_code(0, false), 0);
        assert_eq!(oauth_cli_command_code(512, false), 1);
        assert_eq!(oauth_cli_command_code(513, false), 0);
        assert_eq!(oauth_cli_command_code(-1, false), -1);
        // scheme: 0 other, 1 http, 2 https.
        let url = |allow: bool, scheme: i32, loopback: bool, port: i32| {
            oauth_url_code(
                allow, 20, false, true, scheme, loopback, false, true,
                true, false, port > 0, port,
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
        assert_eq!(url(true, 3, true, 0), -1);
        // No-length-limit variant passes value_len 0.
        assert_eq!(
            oauth_url_code(
                false, 0, false, true, 2, false, false, true, true,
                false, false, 0,
            ),
            1
        );
        assert_eq!(
            oauth_url_code(
                true, 16385, false, true, 2, false, false, true, true,
                false, false, 0,
            ),
            0
        );
    }
}
