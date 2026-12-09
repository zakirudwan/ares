//! Pure decisions from `hermes_sign_in.dart`. Only flags, codes and counts
//! cross the bridge; secrets, tokens, ids, names, urls and content stay in
//! Dart. Guarded arguments are dummies for branches Dart never evaluates.

/// Path prefix is empty exactly at the root path.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_path_prefix_empty(path_is_root: bool) -> bool {
    path_is_root
}

/// WebSocket scheme is the secure spelling for https gateways.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_ws_secure(is_https: bool) -> bool {
    is_https
}

/// Resolve strips one leading slash from the joined path.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_resolve_strip_slash(starts_with_slash: bool) -> bool {
    starts_with_slash
}

/// Parse stage: 0 required, 1 bad scheme, 2 proceed. A missing scheme is
/// prepended with http in Dart, so it always proceeds.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_parse_stage(input_empty: bool, has_scheme: bool, scheme_ok_guarded: bool) -> i64 {
    if input_empty {
        0
    } else if has_scheme && !scheme_ok_guarded {
        1
    } else {
        2
    }
}

/// Host is missing when its trimmed form is empty.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_host_missing(host_trim_empty: bool) -> bool {
    host_trim_empty
}

/// Status count: kind 0 int value, 1 list length, 2 parsed or zero.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_status_count(
    kind: i64,
    int_value: i64,
    list_len: i64,
    parsed_value: i64,
    parse_ok: bool,
) -> i64 {
    match kind {
        0 => int_value,
        1 => list_len,
        _ => {
            if parse_ok {
                parsed_value
            } else {
                0
            }
        }
    }
}

/// Sign-in is possible when ungated or a known flow is offered.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_can_sign_in(
    auth_required: bool,
    supports_password: bool,
    supports_native: bool,
) -> bool {
    !auth_required || supports_password || supports_native
}

/// Summary: 0 not required, 1 both, 2 password, 3 browser, 4 unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_summary_code(
    auth_required: bool,
    supports_password: bool,
    supports_native: bool,
) -> i64 {
    if !auth_required {
        0
    } else if supports_password && supports_native {
        1
    } else if supports_password {
        2
    } else if supports_native {
        3
    } else {
        4
    }
}

/// Access token JSON is valid with map shape and string fields.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_access_token_valid(is_map: bool, id_is_string: bool, secret_is_string: bool) -> bool {
    is_map && id_is_string && secret_is_string
}

/// Native session JSON needs a map and a nonempty string access token.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_native_session_valid(
    is_map: bool,
    access_is_string: bool,
    access_empty_guarded: bool,
) -> bool {
    is_map && access_is_string && !access_empty_guarded
}

/// Refresh token is kept only when it arrived as a string.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_refresh_token_keep(is_string: bool) -> bool {
    is_string
}

/// Expiry seconds: kind 0 int, 1 num truncated, 2 zero.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_expires_value(kind: i64, int_value: i64, num_value: f64) -> i64 {
    match kind {
        0 => int_value,
        1 => num_value as i64,
        _ => 0,
    }
}

/// A separate window vault is read-only.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_read_only(has_window_origin: bool) -> bool {
    has_window_origin
}

/// Loaded entry is kept unless read-only for another origin.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_load_keep(read_only: bool, key_matches_origin_guarded: bool) -> bool {
    !read_only || key_matches_origin_guarded
}

/// Persisting an empty map deletes the stored entry.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_persist_delete(is_empty: bool) -> bool {
    is_empty
}

/// Request port: explicit, else 443 for https or wss, else 80.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_request_port(has_port: bool, port: i64, is_https: bool, is_wss: bool) -> i64 {
    if has_port {
        port
    } else if is_https || is_wss {
        443
    } else {
        80
    }
}

/// A base prefix allows the request path itself or below it.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_prefix_allows(
    prefix_empty: bool,
    path_equals_prefix_guarded: bool,
    path_starts_prefix_slash_guarded: bool,
) -> bool {
    prefix_empty || path_equals_prefix_guarded || path_starts_prefix_slash_guarded
}

/// Longest matching base key wins; ties keep the earlier key.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_best_replace(has_best: bool, key_len: i64, best_len_guarded: i64) -> bool {
    !has_best || key_len > best_len_guarded
}

/// Mutating a read-only vault is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_set_refused(read_only: bool) -> bool {
    read_only
}

/// Clearing an absent entry is a no-op without persisting.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_set_noop(is_null: bool, removed_missing_guarded: bool) -> bool {
    is_null && removed_missing_guarded
}

/// Access headers go out only over TLS with a stored token.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_access_headers_allowed(
    is_https: bool,
    is_wss: bool,
    has_token_guarded: bool,
) -> bool {
    (is_https || is_wss) && has_token_guarded
}

/// Refresh stage: 0 read-only null, 1 share in-flight, 2 no session null,
/// 3 already refreshed, 4 recent failure error, 5 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_refresh_stage(
    read_only: bool,
    has_inflight_guarded: bool,
    has_current_guarded: bool,
    expired_provided_guarded: bool,
    token_matches_guarded: bool,
    failed_recent_guarded: bool,
) -> i64 {
    if read_only {
        0
    } else if has_inflight_guarded {
        1
    } else if !has_current_guarded {
        2
    } else if expired_provided_guarded && !token_matches_guarded {
        3
    } else if failed_recent_guarded {
        4
    } else {
        5
    }
}

/// Refresh response: 0 success, 1 forget session, 2 failure.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_refresh_response_code(status: i64) -> i64 {
    if (200..300).contains(&status) {
        0
    } else if status == 401 || status == 400 {
        1
    } else {
        2
    }
}

/// Access login redirect: 3xx to an Access host or path.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_access_redirect(
    status: i64,
    has_location: bool,
    host_suffix_guarded: bool,
    contains_path_guarded: bool,
) -> bool {
    (300..=399).contains(&status)
        && has_location
        && (host_suffix_guarded || contains_path_guarded)
}

/// Cloudflare refused: 403, non-JSON, Cloudflare server header.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_cloudflare_refused(
    status: i64,
    is_json: bool,
    server_is_cloudflare_guarded: bool,
) -> bool {
    status == 403 && !is_json && server_is_cloudflare_guarded
}

/// Client-certificate reply by status or body markers.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_client_cert_reply(
    status: i64,
    contains_no_cert_guarded: bool,
    contains_ssl_error_guarded: bool,
) -> bool {
    if status == 495 || status == 496 {
        true
    } else if status != 400 {
        false
    } else {
        contains_no_cert_guarded || contains_ssl_error_guarded
    }
}

/// Client-certificate demand markers in a handshake error.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_client_cert_demand(
    has_certificate_required: bool,
    has_bad_certificate: bool,
    has_certificate_unknown: bool,
    has_unknown_ca: bool,
) -> bool {
    has_certificate_required || has_bad_certificate || has_certificate_unknown || has_unknown_ca
}

/// Probe early stage: 0 access blocked, 1 cert required, 2 access blocked
/// without token, 3 not Hermes, 4 decode the body next.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_probe_early_code(
    access_redirect: bool,
    cloudflare_refused: bool,
    token_sent: bool,
    is_json: bool,
    cert_reply_guarded: bool,
    status: i64,
) -> i64 {
    if access_redirect || (cloudflare_refused && token_sent) {
        0
    } else if !is_json && cert_reply_guarded {
        1
    } else if cloudflare_refused {
        2
    } else if !(200..300).contains(&status) || !is_json {
        3
    } else {
        4
    }
}

/// Probe late stage: 3 not Hermes, 4 reachable.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_probe_late_code(decoded_is_map: bool, has_version_guarded: bool) -> i64 {
    if decoded_is_map && has_version_guarded {
        4
    } else {
        3
    }
}

/// Token sign-in first stage: 0 empty invalid, 1 invalid, 2 rate limited,
/// 3 ok, 4 model fallback, 5 failed.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_token_me_code(clean_empty: bool, me_status_guarded: i64) -> i64 {
    if clean_empty {
        0
    } else if me_status_guarded == 401 || me_status_guarded == 403 {
        1
    } else if me_status_guarded == 429 {
        2
    } else if me_status_guarded == 200 {
        3
    } else if me_status_guarded == 404 {
        4
    } else {
        5
    }
}

/// Token model stage: 1 invalid, 2 rate limited, 3 failed, 4 bare check.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_token_model_code(model_status: i64) -> i64 {
    if model_status == 401 || model_status == 403 {
        1
    } else if model_status == 429 {
        2
    } else if !(200..300).contains(&model_status) {
        3
    } else {
        4
    }
}

/// Token bare stage: 0 gateway has no auth, 1 failed, 2 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_token_bare_code(bare_status: i64) -> i64 {
    if (200..300).contains(&bare_status) {
        0
    } else if bare_status != 401 && bare_status != 403 {
        1
    } else {
        2
    }
}

/// Password sign-in: 1 invalid, 2 rate limited, 3 failed, 4 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_password_code(status: i64) -> i64 {
    if status == 401 || status == 403 {
        1
    } else if status == 429 {
        2
    } else if !(200..300).contains(&status) {
        3
    } else {
        4
    }
}

/// Browser callback matches path, state and a nonempty code.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_browser_callback_matches(
    path_is_callback: bool,
    state_matches_guarded: bool,
    code_nonempty_guarded: bool,
) -> bool {
    path_is_callback && state_matches_guarded && code_nonempty_guarded
}

/// Provider query parameter is included only when nonempty.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_provider_included(has_provider: bool, provider_nonempty_guarded: bool) -> bool {
    has_provider && provider_nonempty_guarded
}

/// Auth-me reply is usable on 200 with a map body.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_me_ok(status: i64, decoded_is_map_guarded: bool) -> bool {
    status == 200 && decoded_is_map_guarded
}

/// Label source: 0 display name, 1 email, 2 user id, 3 fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_label_code(has_display: bool, has_email: bool, has_user_id: bool) -> i64 {
    if has_display {
        0
    } else if has_email {
        1
    } else if has_user_id {
        2
    } else {
        3
    }
}

/// Error description source: 0 os message, 1 socket message, 2 http
/// message, 3 toString.
#[flutter_rust_bridge::frb(sync)]
pub fn hs_describe_code(
    is_socket: bool,
    os_message_nonempty_guarded: bool,
    is_http_guarded: bool,
) -> i64 {
    if is_socket {
        i64::from(!os_message_nonempty_guarded)
    } else if is_http_guarded {
        2
    } else {
        3
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn url_and_status_decisions() {
        assert!(hs_path_prefix_empty(true));
        assert!(!hs_ws_secure(false));
        assert!(hs_resolve_strip_slash(true));
        assert_eq!(hs_parse_stage(true, false, false), 0);
        assert_eq!(hs_parse_stage(false, true, false), 1);
        assert_eq!(hs_parse_stage(false, false, false), 2);
        assert_eq!(hs_parse_stage(false, true, true), 2);
        assert!(hs_host_missing(true));
        assert_eq!(hs_status_count(0, 7, 0, 0, false), 7);
        assert_eq!(hs_status_count(1, 0, 3, 0, false), 3);
        assert_eq!(hs_status_count(2, 0, 0, 5, true), 5);
        assert_eq!(hs_status_count(2, 0, 0, 5, false), 0);
        assert!(hs_can_sign_in(false, false, false));
        assert!(!hs_can_sign_in(true, false, false));
        assert_eq!(hs_summary_code(false, true, true), 0);
        assert_eq!(hs_summary_code(true, true, true), 1);
        assert_eq!(hs_summary_code(true, true, false), 2);
        assert_eq!(hs_summary_code(true, false, true), 3);
        assert_eq!(hs_summary_code(true, false, false), 4);
    }

    #[test]
    fn vault_and_probe_decisions() {
        assert!(hs_access_token_valid(true, true, true));
        assert!(!hs_access_token_valid(true, true, false));
        assert!(hs_native_session_valid(true, true, false));
        assert!(!hs_native_session_valid(true, true, true));
        assert!(hs_refresh_token_keep(true));
        assert_eq!(hs_expires_value(0, 9, 0.0), 9);
        assert_eq!(hs_expires_value(1, 0, 9.9), 9);
        assert_eq!(hs_expires_value(2, 9, 9.9), 0);
        assert!(hs_read_only(true));
        assert!(hs_load_keep(false, false));
        assert!(!hs_load_keep(true, false));
        assert!(hs_persist_delete(true));
        assert_eq!(hs_request_port(true, 9119, false, false), 9119);
        assert_eq!(hs_request_port(false, 0, false, true), 443);
        assert_eq!(hs_request_port(false, 0, false, false), 80);
        assert!(hs_prefix_allows(true, false, false));
        assert!(!hs_prefix_allows(false, false, false));
        assert!(hs_best_replace(false, 1, 99));
        assert!(!hs_best_replace(true, 5, 5));
        assert!(hs_set_refused(true));
        assert!(hs_set_noop(true, true));
        assert!(!hs_access_headers_allowed(false, false, true));
        assert_eq!(hs_refresh_stage(true, false, false, false, false, false), 0);
        assert_eq!(hs_refresh_stage(false, true, false, false, false, false), 1);
        assert_eq!(hs_refresh_stage(false, false, false, false, false, false), 2);
        assert_eq!(hs_refresh_stage(false, false, true, true, false, false), 3);
        assert_eq!(hs_refresh_stage(false, false, true, false, false, true), 4);
        assert_eq!(hs_refresh_stage(false, false, true, false, false, false), 5);
        assert_eq!(hs_refresh_response_code(204), 0);
        assert_eq!(hs_refresh_response_code(400), 1);
        assert_eq!(hs_refresh_response_code(500), 2);
        assert!(hs_access_redirect(302, true, true, false));
        assert!(!hs_access_redirect(200, true, true, true));
        assert!(hs_cloudflare_refused(403, false, true));
        assert!(hs_client_cert_reply(496, false, false));
        assert!(hs_client_cert_reply(400, true, false));
        assert!(!hs_client_cert_reply(403, true, true));
        assert!(hs_client_cert_demand(false, false, false, true));
        assert_eq!(hs_probe_early_code(true, false, false, true, false, 200), 0);
        assert_eq!(hs_probe_early_code(false, true, true, false, false, 403), 0);
        assert_eq!(hs_probe_early_code(false, false, false, false, true, 400), 1);
        assert_eq!(hs_probe_early_code(false, true, false, false, false, 403), 2);
        assert_eq!(hs_probe_early_code(false, false, false, true, false, 500), 3);
        assert_eq!(hs_probe_early_code(false, false, false, true, false, 200), 4);
        assert_eq!(hs_probe_late_code(true, true), 4);
        assert_eq!(hs_probe_late_code(true, false), 3);
        assert_eq!(hs_token_me_code(true, 200), 0);
        assert_eq!(hs_token_me_code(false, 404), 4);
        assert_eq!(hs_token_model_code(200), 4);
        assert_eq!(hs_token_bare_code(200), 0);
        assert_eq!(hs_token_bare_code(401), 2);
        assert_eq!(hs_password_code(429), 2);
        assert_eq!(hs_password_code(204), 4);
        assert!(hs_browser_callback_matches(true, true, true));
        assert!(hs_provider_included(true, true));
        assert!(!hs_provider_included(false, true));
        assert!(hs_me_ok(200, true));
        assert_eq!(hs_label_code(false, true, true), 1);
        assert_eq!(hs_label_code(false, false, false), 3);
        assert_eq!(hs_describe_code(true, true, false), 0);
        assert_eq!(hs_describe_code(true, false, false), 1);
        assert_eq!(hs_describe_code(false, false, true), 2);
        assert_eq!(hs_describe_code(false, false, false), 3);
    }
}
