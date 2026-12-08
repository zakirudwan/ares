//! Mobile-push validation, Projects-root validation and session-scan paging
//! pure decisions. Dart keeps HTTP, SharedPreferences, objects and the
//! original implementations as fallback. Non-ASCII whitespace declines
//! (["-1"]) wherever Dart trim Unicode semantics could differ.

fn valid_identifier(value: &str, max_length: i32) -> bool {
    !value.is_empty()
        && max_length >= 0
        && value.len() <= max_length as usize
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b':' | b'@' | b'-'))
}

/// MobilePushApi.validIdentifier: 1 valid, 0 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn push_valid_identifier_code(value: Option<String>, max_length: i32) -> i32 {
    match value {
        Some(v) if valid_identifier(&v, max_length) => 1,
        _ => 0,
    }
}

/// MobilePushApi.sessionScope: 1 authorized, 0 explicit, -1 invalid.
/// Dart passes scope already defaulted (null becomes explicit, a
/// non-String becomes empty) and ids with non-Strings blanked.
#[flutter_rust_bridge::frb(sync)]
pub fn push_session_scope_code(scope: String, ids_is_list: bool, ids: Vec<String>) -> i32 {
    if !ids_is_list {
        return -1;
    }
    match scope.as_str() {
        "authorized" if ids.is_empty() => 1,
        "explicit"
            if !ids.is_empty()
                && ids.len() <= 128
                && ids.iter().all(|id| valid_identifier(id, 200)) =>
        {
            0
        }
        _ => -1,
    }
}

/// MobilePushApi.validateSessionIds: ["-1"] invalid, else ["1", deduped...]
/// in first-seen order, exactly like Dart toSet.
#[flutter_rust_bridge::frb(sync)]
pub fn push_validate_session_ids_plan(sessions: Vec<String>) -> Vec<String> {
    if sessions.is_empty()
        || sessions.len() > 128
        || sessions.iter().any(|id| !valid_identifier(id, 200))
    {
        return vec!["-1".to_string()];
    }
    let mut out = vec!["1".to_string()];
    for id in sessions {
        if !out[1..].contains(&id) {
            out.push(id);
        }
    }
    out
}

/// MobilePushApi.capabilities gate before the VAPID decode, which stays
/// Dart: 1 proceed, 0 unavailable.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn push_capabilities_gate_code(
    schema_is_one: bool,
    fence_is_one: bool,
    enabled_true: bool,
    transports_is_list: bool,
    transports_has_webpush: bool,
    key: Option<String>,
) -> i32 {
    let key_ok = key.is_some_and(|k| {
        k.len() == 87
            && k.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    });
    i32::from(
        schema_is_one
            && fence_is_one
            && enabled_true
            && transports_is_list
            && transports_has_webpush
            && key_ok,
    )
}

/// Authorized-mode support check after the VAPID decode: 1 ok, 0 refuse.
#[flutter_rust_bridge::frb(sync)]
pub fn push_authorized_modes_code(
    authorized: bool,
    modes_is_list: bool,
    modes_has_authorized: bool,
) -> i32 {
    i32::from(!authorized || (modes_is_list && modes_has_authorized))
}

/// MobilePushApi.events authority pre-check: 1 ok, 0 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn push_events_authority_code(
    authorized: bool,
    installation_is_string: bool,
    generation_is_int: bool,
    generation: f64,
) -> i32 {
    i32::from(
        !authorized || (installation_is_string && generation_is_int && generation > 0.0),
    )
}

/// MobilePushApi.events response authority check: 1 ok, 0 mismatch.
/// Equality itself stays Dart; this is only the decision over its results.
#[flutter_rust_bridge::frb(sync)]
pub fn push_events_response_code(
    authorized: bool,
    installation_matches: bool,
    generation_is_int: bool,
    generation_matches: bool,
    scope_authorized: bool,
) -> i32 {
    i32::from(
        !authorized
            || (installation_matches
                && generation_is_int
                && generation_matches
                && scope_authorized),
    )
}

const ASCII_WS: &[char] = &[' ', '\t', '\n', '\x0b', '\x0c', '\r'];

/// ProjectsRootPreference.validate: ["-1"] decline, ["0"] empty,
/// ["1"] notAbsolute, ["2"] unsafeSegments, ["3", normalized] valid.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_root_validate_plan(raw: String) -> Vec<String> {
    if raw
        .chars()
        .any(|c| !c.is_ascii() && (c.is_whitespace() || c == '\u{feff}'))
    {
        return vec!["-1".to_string()];
    }
    let trimmed = raw.trim_matches(ASCII_WS);
    if trimmed.is_empty() {
        return vec!["0".to_string()];
    }
    if !trimmed.starts_with('/') {
        return vec!["1".to_string()];
    }
    if trimmed
        .chars()
        .any(|c| (c as u32) <= 0x1f || c as u32 == 0x7f || c == '\\')
    {
        return vec!["2".to_string()];
    }
    let segments: Vec<&str> = trimmed.split('/').filter(|s| !s.is_empty()).collect();
    if segments.is_empty() || segments.iter().any(|s| *s == "." || *s == "..") {
        return vec!["2".to_string()];
    }
    vec!["3".to_string(), format!("/{}", segments.join("/"))]
}

fn encode_component(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'!'
            | b'~' | b'*' | b'\'' | b'(' | b')' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

/// ProjectsRootPreference storage key (Uri.encodeComponent namespace).
#[flutter_rust_bridge::frb(sync)]
pub fn projects_root_key(identity: String) -> String {
    format!("projects_root.{}.path", encode_component(&identity))
}

/// SharedSessionScan.load flight choice: -1 closed, 1 start a new flight,
/// 0 join the current one.
#[flutter_rust_bridge::frb(sync)]
pub fn scan_flight_code(
    closed: bool,
    has_current: bool,
    flight_revision: f64,
    revision: f64,
) -> i32 {
    if closed {
        -1
    } else if !has_current || flight_revision != revision {
        1
    } else {
        0
    }
}

/// SharedSessionScan.isCurrent: 1 current, 0 not.
#[flutter_rust_bridge::frb(sync)]
pub fn scan_is_current_code(closed: bool, revision: f64, current_revision: f64) -> i32 {
    i32::from(!closed && revision == current_revision)
}

/// SessionBrowserLoader paging stop decision:
/// [should_break, pin_bound, zero_new_pages] after this page.
#[flutter_rust_bridge::frb(sync)]
pub fn scan_page_plan(
    new_rows: i32,
    pins_on_page: i32,
    pin_bound: i32,
    zero_new_pages: i32,
    page_size: i32,
) -> Vec<i32> {
    let pin_bound = pin_bound.max(pins_on_page);
    if new_rows != 0 {
        return vec![0, pin_bound, 0];
    }
    let zero_new_pages = zero_new_pages + 1;
    let required = if pin_bound == 0 {
        1
    } else {
        pin_bound / page_size.max(1) + 1
    };
    vec![i32::from(zero_new_pages >= required), pin_bound, zero_new_pages]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn push_decisions() {
        assert_eq!(push_valid_identifier_code(Some("a.B:c@d-e_1".into()), 200), 1);
        assert_eq!(push_valid_identifier_code(Some("".into()), 200), 0);
        assert_eq!(push_valid_identifier_code(Some("a b".into()), 200), 0);
        assert_eq!(push_valid_identifier_code(Some("é".into()), 200), 0);
        assert_eq!(push_valid_identifier_code(None, 200), 0);
        assert_eq!(push_valid_identifier_code(Some("abc".into()), 2), 0);
        assert_eq!(push_session_scope_code("authorized".into(), true, vec![]), 1);
        assert_eq!(
            push_session_scope_code("authorized".into(), true, vec!["a".into()]),
            -1
        );
        assert_eq!(push_session_scope_code("explicit".into(), true, vec!["a".into()]), 0);
        assert_eq!(push_session_scope_code("explicit".into(), true, vec![]), -1);
        assert_eq!(push_session_scope_code("explicit".into(), false, vec![]), -1);
        assert_eq!(push_session_scope_code("other".into(), true, vec![]), -1);
        assert_eq!(
            push_validate_session_ids_plan(vec!["b".into(), "a".into(), "b".into()]),
            vec!["1", "b", "a"]
        );
        assert_eq!(push_validate_session_ids_plan(vec![]), vec!["-1"]);
        assert_eq!(
            push_validate_session_ids_plan(vec!["bad id".into()]),
            vec!["-1"]
        );
        let key = "A".repeat(87);
        assert_eq!(
            push_capabilities_gate_code(true, true, true, true, true, Some(key.clone())),
            1
        );
        assert_eq!(
            push_capabilities_gate_code(true, true, false, true, true, Some(key)),
            0
        );
        assert_eq!(
            push_capabilities_gate_code(true, true, true, true, true, Some("short".into())),
            0
        );
        assert_eq!(push_authorized_modes_code(false, false, false), 1);
        assert_eq!(push_authorized_modes_code(true, true, false), 0);
        assert_eq!(push_events_authority_code(true, true, true, 1.0), 1);
        assert_eq!(push_events_authority_code(true, true, true, 0.0), 0);
        assert_eq!(push_events_authority_code(false, false, false, 0.0), 1);
        assert_eq!(push_events_response_code(true, true, true, true, true), 1);
        assert_eq!(push_events_response_code(true, true, false, true, true), 0);
    }

    #[test]
    fn root_and_scan_decisions() {
        assert_eq!(projects_root_validate_plan("  ".into()), vec!["0"]);
        assert_eq!(projects_root_validate_plan("relative/x".into()), vec!["1"]);
        assert_eq!(projects_root_validate_plan("/a/../b".into()), vec!["2"]);
        assert_eq!(projects_root_validate_plan("/".into()), vec!["2"]);
        assert_eq!(projects_root_validate_plan("/a\\b".into()), vec!["2"]);
        assert_eq!(
            projects_root_validate_plan(" //srv//Projects/ ".into()),
            vec!["3", "/srv/Projects"]
        );
        assert_eq!(
            projects_root_validate_plan("/srv/Projets é".into()),
            vec!["3", "/srv/Projets é"]
        );
        assert_eq!(projects_root_validate_plan("\u{00a0}/srv".into()), vec!["-1"]);
        assert_eq!(projects_root_key("a/b c".into()), "projects_root.a%2Fb%20c.path");
        assert_eq!(scan_flight_code(true, true, 1.0, 1.0), -1);
        assert_eq!(scan_flight_code(false, false, 0.0, 0.0), 1);
        assert_eq!(scan_flight_code(false, true, 1.0, 2.0), 1);
        assert_eq!(scan_flight_code(false, true, 2.0, 2.0), 0);
        assert_eq!(scan_is_current_code(false, 2.0, 2.0), 1);
        assert_eq!(scan_is_current_code(true, 2.0, 2.0), 0);
        assert_eq!(scan_page_plan(5, 3, 0, 2, 100), vec![0, 3, 0]);
        assert_eq!(scan_page_plan(0, 0, 0, 0, 100), vec![1, 0, 1]);
        assert_eq!(scan_page_plan(0, 150, 0, 0, 100), vec![0, 150, 1]);
        assert_eq!(scan_page_plan(0, 150, 150, 1, 100), vec![1, 150, 2]);
    }
}
