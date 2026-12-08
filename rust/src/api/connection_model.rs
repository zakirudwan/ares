//! Saved-connection decisions. Dart keeps Uri parsing, objects, secure
//! storage and originals as fallback; secret values never enter Rust,
//! only presence booleans computed in Dart. Non-ASCII text declines
//! where Dart Unicode trim/lowercase must stay exact.

fn ascii(s: &str) -> bool {
    s.is_ascii()
}

/// 1 browser sign-in, 0 not. Exact Dart `usesBrowserSignIn`.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_browser_signin_code(single_login: bool, method: String) -> i32 {
    i32::from(single_login && method == "browser")
}

/// 1 local device, 0 not. Exact Dart `isLocalDevice`.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_local_device_code(single_login: bool, method: String) -> i32 {
    i32::from(single_login && method == "local_device")
}

/// 1 dashboard auth available, 0 not. Presence booleans only; exact
/// Dart `hasDashboardAuth` combination.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_dashboard_auth_code(
    proxied: bool,
    single_login: bool,
    token_present: bool,
    user_present: bool,
    password_present: bool,
) -> i32 {
    i32::from(proxied || single_login || token_present || (user_present && password_present))
}

/// Dashboard port; -1 decline when a port is not an exact i32.
/// Exact Dart `dashboardPort`: override wins, else https port, else 9119.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_dashboard_port(has_override: bool, override_port: f64, use_https: bool, port: f64) -> i32 {
    let chosen = if has_override {
        override_port
    } else if use_https {
        port
    } else {
        9119.0
    };
    if chosen.fract() != 0.0 || chosen < -2147483648.0 || chosen > 2147483647.0 {
        return -1;
    }
    chosen as i32
}

/// Join base URL with optional prefix, exact Dart `joinBaseUrl`:
/// strip one trailing slash from base, ensure one leading slash on a
/// non-empty prefix, strip one trailing slash from prefix.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_join_base_url(base_url: String, path_prefix: String) -> String {
    let mut url = base_url
        .strip_suffix('/')
        .unwrap_or(&base_url)
        .to_string();
    if !path_prefix.is_empty() {
        let mut prefix = if path_prefix.starts_with('/') {
            path_prefix.clone()
        } else {
            format!("/{path_prefix}")
        };
        if let Some(stripped) = prefix.strip_suffix('/') {
            prefix = stripped.to_string();
        }
        url.push_str(&prefix);
    }
    url
}

/// Normalize pre-check flattened [detected_https, inferred_port,
/// trimmed_empty] as 0/1 and port, or [-1] decline non-ASCII /
/// inexact fallback port so Dart trim/lowercase stays exact.
/// Uri parsing itself stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_normalize_plan(input: String, has_fallback: bool, fallback_port: f64) -> Vec<i32> {
    if !ascii(&input) {
        return vec![-1];
    }
    if has_fallback
        && (fallback_port.fract() != 0.0
            || fallback_port < -2147483648.0
            || fallback_port > 2147483647.0)
    {
        return vec![-1];
    }
    let raw = input.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}');
    let detected = raw.to_ascii_lowercase().starts_with("https://");
    let inferred = if has_fallback {
        fallback_port as i32
    } else if detected {
        443
    } else {
        8642
    };
    vec![i32::from(detected), inferred, i32::from(raw.is_empty())]
}

/// toMap inclusion mask bits in Dart order: gateway_prefix,
/// dashboard_prefix, dashboard_proxied, desktop_gateway_url,
/// dashboard_username, gateway_profile, client_certificate,
/// single_login block, fleet_reconnect, tailnet_enabled.
/// Presence booleans only (non-empty computed in Dart).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn conn_to_map_mask(
    gateway_prefix: bool,
    dashboard_prefix: bool,
    proxied: bool,
    desktop_url: bool,
    username: bool,
    profile: bool,
    certificate: bool,
    single_login: bool,
    fleet_reconnect: bool,
    tailnet: bool,
) -> i32 {
    let flags = [
        gateway_prefix,
        dashboard_prefix,
        proxied,
        desktop_url,
        username,
        profile,
        certificate,
        single_login,
        fleet_reconnect,
        tailnet,
    ];
    flags
        .iter()
        .enumerate()
        .map(|(i, f)| if *f { 1 << i } else { 0 })
        .sum()
}

/// fromMap nonEmpty: ["1", trimmed], ["0"] null, ["-1"] decline
/// non-ASCII so Dart Unicode trim stays exact. Non-secret fields only.
#[flutter_rust_bridge::frb(sync)]
pub fn conn_non_empty_plan(value: String, present: bool) -> Vec<String> {
    if !present {
        return vec!["0".into()];
    }
    if !ascii(&value) {
        return vec!["-1".into()];
    }
    let trimmed = value.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}');
    if trimmed.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), trimmed.to_string()]
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn connection_decisions() {
        assert_eq!(conn_browser_signin_code(true, "browser".into()), 1);
        assert_eq!(conn_browser_signin_code(false, "browser".into()), 0);
        assert_eq!(conn_local_device_code(true, "local_device".into()), 1);
        assert_eq!(conn_dashboard_auth_code(false, false, false, true, false), 0);
        assert_eq!(conn_dashboard_auth_code(false, false, false, true, true), 1);
        assert_eq!(conn_dashboard_auth_code(false, false, true, false, false), 1);
        assert_eq!(conn_dashboard_port(true, 9443.0, false, 8642.0), 9443);
        assert_eq!(conn_dashboard_port(false, 0.0, true, 443.0), 443);
        assert_eq!(conn_dashboard_port(false, 0.0, false, 8642.0), 9119);
        assert_eq!(conn_dashboard_port(false, 0.0, true, 1.5), -1);
        assert_eq!(conn_join_base_url("https://h:443/".into(), "api/".into()), "https://h:443/api");
        assert_eq!(conn_join_base_url("https://h".into(), "".into()), "https://h");
        assert_eq!(conn_join_base_url("https://h//".into(), "/".into()), "https://h/");
        assert_eq!(conn_join_base_url("https://h".into(), "/api".into()), "https://h/api");
    }

    #[test]
    fn normalize_and_map() {
        assert_eq!(conn_normalize_plan(" https://Example.com ".into(), false, 0.0), vec![1, 443, 0]);
        assert_eq!(conn_normalize_plan("example.com".into(), true, 8443.0), vec![0, 8443, 0]);
        assert_eq!(conn_normalize_plan("  ".into(), false, 0.0), vec![0, 8642, 1]);
        assert_eq!(conn_normalize_plan("exämple.com".into(), false, 0.0), vec![-1]);
        assert_eq!(
            conn_to_map_mask(true, false, true, false, false, false, false, true, false, true),
            1 + 4 + 128 + 512
        );
        assert_eq!(conn_non_empty_plan(" sol ".into(), true), vec!["1", "sol"]);
        assert_eq!(conn_non_empty_plan("  ".into(), true), vec!["0"]);
        assert_eq!(conn_non_empty_plan("".into(), false), vec!["0"]);
        assert_eq!(conn_non_empty_plan("söl".into(), true), vec!["-1"]);
    }
}
