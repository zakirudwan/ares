//! NextGen slash catalogue and desktop power-event decisions. Dart keeps
//! gateways, caches, channels, objects and originals as fallback.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\r' | '\x0b' | '\x0c'))
}

/// Cache scope key: profile and session joined by NUL, nulls as empty.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_scope_key(
    has_profile: bool,
    profile: String,
    has_session: bool,
    session_id: String,
) -> String {
    format!(
        "{}\u{0}{}",
        if has_profile { &profile } else { "" },
        if has_session { &session_id } else { "" }
    )
}

/// 1 rescope, 0 same gateway object and key (no-op).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_scope_changed_code(identical_gateway: bool, key_equal: bool) -> i32 {
    i32::from(!(identical_gateway && key_equal))
}

/// Resolve decision: -1 decline (non-ASCII name, Dart lowercase stays
/// exact), 0 null, 1 known lookup token, 2 local token, 3 screen token,
/// 4 fallback token with details pending. Membership booleans are computed
/// by Dart from its constant sets.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn catalog_resolve_code(
    name: String,
    is_local: bool,
    is_screen: bool,
    exec_unsupported: bool,
    has_lookup: bool,
    known_present: bool,
    in_fallback: bool,
) -> i32 {
    if !name.is_ascii() {
        return -1;
    }
    if is_local {
        return if known_present { 1 } else { 2 };
    }
    if is_screen {
        return if known_present { 1 } else { 3 };
    }
    if exec_unsupported {
        return 0;
    }
    if has_lookup {
        return if known_present { 1 } else { 0 };
    }
    if !in_fallback {
        return 0;
    }
    4
}

/// Ensure-loaded decision: 0 no-op (offline/disposed/cached/fresh failure),
/// 1 return the in-flight future, 2 start a load.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn catalog_ensure_code(
    has_gateway: bool,
    disposed: bool,
    connected: bool,
    has_flight: bool,
    has_lookup: bool,
    stale: bool,
    failed_recently: bool,
) -> i32 {
    if !has_gateway || disposed || !connected {
        return 0;
    }
    if has_flight {
        return 1;
    }
    if (has_lookup && !stale) || failed_recently {
        return 0;
    }
    2
}

/// 1 runs on gateway, 0 goes out as a prompt.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_runs_code(exec_unsupported: bool, disposed: bool, resolved: bool) -> i32 {
    i32::from(!exec_unsupported && !disposed && resolved)
}

fn bare_alias(v: &str) -> String {
    trim_ascii(v)
        .trim_start_matches('/')
        .to_ascii_lowercase()
}

/// Alias map flattened [alias, canonical, ...]: bare key/value (trim, strip
/// leading slashes, lowercase), identity and whitespace/slash keys dropped,
/// later rows win keeping first position (Dart map literal). ["-1"] decline
/// on ragged input or non-ASCII so Dart Unicode trim/lowercase stays exact.
/// Non-string canon rows arrive as empty strings from Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aliases_plan(keys: Vec<String>, values: Vec<String>) -> Vec<String> {
    if keys.len() != values.len()
        || keys.iter().chain(values.iter()).any(|s| !s.is_ascii())
    {
        return vec!["-1".into()];
    }
    let mut out: Vec<String> = Vec::new();
    for (k, v) in keys.iter().zip(values.iter()) {
        let key = bare_alias(k);
        let value = bare_alias(v);
        if key.is_empty()
            || value.is_empty()
            || key == value
            || key.chars().any(|c| c.is_ascii_whitespace() || c == '/')
        {
            continue;
        }
        if let Some(pos) = out.iter().step_by(2).position(|e| *e == key) {
            out[pos * 2 + 1] = value;
        } else {
            out.push(key);
            out.push(value);
        }
    }
    out
}

/// 1 notify listeners, 0 disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_notify_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Power listener start: 1 start, 0 already started or disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn power_start_code(started: bool, disposed: bool) -> i32 {
    i32::from(!started && !disposed)
}

/// Power channel call: 1 handle onPowerEvent, 0 ignore.
#[flutter_rust_bridge::frb(sync)]
pub fn power_call_code(disposed: bool, is_power_event: bool) -> i32 {
    i32::from(!disposed && is_power_event)
}

/// Lock probe: 1 ask the runner, 0 disposed (answer null).
#[flutter_rust_bridge::frb(sync)]
pub fn power_probe_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// User-activity signals (lifecycle resumed / view focused / pointer down /
/// key down): 1 note activity, 0 ignore. The event-kind boolean is Dart's.
#[flutter_rust_bridge::frb(sync)]
pub fn power_activity_code(disposed: bool, is_activity_event: bool) -> i32 {
    i32::from(!disposed && is_activity_event)
}

/// Dispose: 0 already disposed, 1 dispose without unwiring (never started),
/// 2 dispose and unwire channel/observers.
#[flutter_rust_bridge::frb(sync)]
pub fn power_dispose_code(disposed: bool, started: bool) -> i32 {
    if disposed {
        0
    } else if started {
        2
    } else {
        1
    }
}

/// 1 clear the gate lock probe (it is still this listener's), 0 leave it.
#[flutter_rust_bridge::frb(sync)]
pub fn power_probe_clear_code(probe_is_ours: bool) -> i32 {
    i32::from(probe_is_ours)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_decisions() {
        assert_eq!(
            catalog_scope_key(true, "p".into(), false, "x".into()),
            "p\u{0}"
        );
        assert_eq!(catalog_scope_changed_code(true, true), 0);
        assert_eq!(catalog_scope_changed_code(true, false), 1);
        // Local/screen beat exec-unsupported; known wins over fresh token.
        assert_eq!(
            catalog_resolve_code("new".into(), true, false, true, false, false, false),
            2
        );
        assert_eq!(
            catalog_resolve_code("kanban".into(), false, true, true, true, true, false),
            1
        );
        assert_eq!(
            catalog_resolve_code("x".into(), false, false, true, false, false, true),
            0
        );
        assert_eq!(
            catalog_resolve_code("x".into(), false, false, false, true, false, true),
            0
        );
        assert_eq!(
            catalog_resolve_code("x".into(), false, false, false, false, false, true),
            4
        );
        assert_eq!(
            catalog_resolve_code("é".into(), true, false, false, false, false, false),
            -1
        );
        assert_eq!(
            catalog_ensure_code(true, false, true, true, false, false, false),
            1
        );
        assert_eq!(
            catalog_ensure_code(true, false, true, false, true, true, false),
            2
        );
        assert_eq!(
            catalog_ensure_code(true, false, false, false, false, false, false),
            0
        );
        assert_eq!(
            catalog_ensure_code(true, false, true, false, false, false, true),
            0
        );
        assert_eq!(catalog_runs_code(false, false, true), 1);
        assert_eq!(catalog_runs_code(false, true, true), 0);
        assert_eq!(catalog_notify_code(true), 0);
    }

    #[test]
    fn aliases_and_power() {
        let plan = catalog_aliases_plan(
            vec![
                " /BG ".into(),
                "bg".into(),
                "same".into(),
                "a b".into(),
                "".into(),
            ],
            vec![
                "Background".into(),
                "/other".into(),
                "same".into(),
                "x".into(),
                "y".into(),
            ],
        );
        assert_eq!(plan, vec!["bg".to_string(), "other".to_string()]);
        assert_eq!(
            catalog_aliases_plan(vec!["é".into()], vec!["x".into()]),
            vec!["-1".to_string()]
        );
        assert_eq!(
            catalog_aliases_plan(vec!["a".into()], vec![]),
            vec!["-1".to_string()]
        );
        assert_eq!(power_start_code(false, false), 1);
        assert_eq!(power_start_code(true, false), 0);
        assert_eq!(power_call_code(false, true), 1);
        assert_eq!(power_call_code(false, false), 0);
        assert_eq!(power_probe_code(true), 0);
        assert_eq!(power_activity_code(false, true), 1);
        assert_eq!(power_activity_code(true, true), 0);
        assert_eq!(power_dispose_code(true, true), 0);
        assert_eq!(power_dispose_code(false, false), 1);
        assert_eq!(power_dispose_code(false, true), 2);
        assert_eq!(power_probe_clear_code(true), 1);
    }
}
