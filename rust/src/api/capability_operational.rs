//! Capability-registry and operational-activity decisions. Dart keeps
//! maps, objects, SharedPreferences and originals as fallback.

const LIMIT: f64 = 9_007_199_254_740_992.0;

/// Family of a method: prefix before first dot, `turn` aliased.
#[flutter_rust_bridge::frb(sync)]
pub fn cap_family(method: String) -> String {
    let prefix = method.split('.').next().unwrap_or("");
    if prefix == "turn" {
        "turn_recovery".to_string()
    } else {
        prefix.to_string()
    }
}

/// Support verdict index (0 unknown, 1 supported, 2 unsupported):
/// probed wins, else advertised family means supported.
#[flutter_rust_bridge::frb(sync)]
pub fn cap_support_code(probed: i32, advertised: bool) -> i32 {
    if (0..=2).contains(&probed) {
        probed
    } else if advertised {
        1
    } else {
        0
    }
}

/// Failure verdict: 2 unsupported (unknown method), 1 supported
/// (domain error proves it ran), 0 ignore (transport), -1 decline
/// non-ASCII message so Dart Unicode lowercase stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn cap_failure_code(
    has_code: bool,
    code: f64,
    has_reason: bool,
    reason: String,
    message: String,
) -> i32 {
    if !message.is_ascii() {
        return -1;
    }
    let lower = message.to_ascii_lowercase();
    if (has_code && code == -32601.0)
        || lower.contains("unknown method")
        || lower.contains("method not found")
    {
        return 2;
    }
    if has_reason && (reason == "connection_closed" || reason == "gateway_ready_drift") {
        return 0;
    }
    if has_code {
        return 1;
    }
    if lower.contains("timeout")
        || lower.contains("timed out")
        || lower.contains("connection closed")
        || lower.contains("not connected")
    {
        0
    } else {
        1
    }
}

/// 1 when recording `next` changes current verdict (-1 = none).
#[flutter_rust_bridge::frb(sync)]
pub fn cap_record_changed_code(current: i32, next: i32) -> i32 {
    i32::from(current != next)
}

const STATES: [&str; 7] = [
    "submitted",
    "running",
    "needsInput",
    "reconciling",
    "unknown",
    "completed",
    "failed",
];

/// Operational state index by name, or -1.
#[flutter_rust_bridge::frb(sync)]
pub fn op_state_index(name: String) -> i32 {
    STATES
        .iter()
        .position(|s| *s == name)
        .map_or(-1, |i| i32::try_from(i).unwrap_or(-1))
}

/// 1 when state index is unresolved (not unknown/completed/failed).
#[flutter_rust_bridge::frb(sync)]
pub fn op_unresolved_code(state: i32) -> i32 {
    i32::from(matches!(state, 0..=3))
}

/// 1 when an id field is a non-empty string of at most 512 UTF-16
/// units (Dart passes its own length).
#[flutter_rust_bridge::frb(sync)]
pub fn op_id_code(is_string: bool, length: i32) -> i32 {
    i32::from(is_string && (1..=512).contains(&length))
}

/// Retained-row indices, newest first (time desc, key asc): unresolved
/// never expire, finished kept 7 days and at most 256. Declines [-1]
/// on ragged/non-finite/inexact input or non-ASCII keys (Dart
/// compareTo is UTF-16 code-unit order).
#[flutter_rust_bridge::frb(sync)]
pub fn op_retained_plan(
    states: Vec<i32>,
    updated: Vec<f64>,
    keys: Vec<String>,
    now_ms: f64,
) -> Vec<i32> {
    let n = states.len();
    if updated.len() != n
        || keys.len() != n
        || !now_ms.is_finite()
        || now_ms.abs() > LIMIT
        || states.iter().any(|s| !(0..=6).contains(s))
        || updated
            .iter()
            .any(|u| !u.is_finite() || u.abs() > LIMIT)
        || keys.iter().any(|k| !k.is_ascii())
    {
        return vec![-1];
    }
    let cutoff = now_ms - 7.0 * 24.0 * 60.0 * 60.0 * 1000.0;
    let newest = |a: &usize, b: &usize| {
        updated[*b]
            .partial_cmp(&updated[*a])
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| keys[*a].cmp(&keys[*b]))
    };
    let mut finished: Vec<usize> = (0..n)
        .filter(|i| !matches!(states[*i], 0..=3) && updated[*i] >= cutoff)
        .collect();
    finished.sort_by(newest);
    finished.truncate(256);
    let mut kept: Vec<usize> = (0..n).filter(|i| matches!(states[*i], 0..=3)).collect();
    kept.extend(finished);
    kept.sort_by(newest);
    kept.iter()
        .map(|i| i32::try_from(*i).unwrap_or(-1))
        .collect()
}

/// 1 when a resolved lineage root should be applied to a row.
#[flutter_rust_bridge::frb(sync)]
pub fn op_root_apply_code(
    scope_match: bool,
    has_root: bool,
    root_length: i32,
    root_is_current: bool,
) -> i32 {
    i32::from(scope_match && has_root && (1..=512).contains(&root_length) && !root_is_current)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn capability_decisions() {
        assert_eq!(cap_family("turn.submit".into()), "turn_recovery");
        assert_eq!(cap_family("projects.list".into()), "projects");
        assert_eq!(cap_family("solo".into()), "solo");
        assert_eq!(cap_support_code(-1, true), 1);
        assert_eq!(cap_support_code(-1, false), 0);
        assert_eq!(cap_support_code(2, true), 2);
        assert_eq!(cap_failure_code(true, -32601.0, false, "".into(), "x".into()), 2);
        assert_eq!(
            cap_failure_code(false, 0.0, false, "".into(), "Method Not Found".into()),
            2
        );
        assert_eq!(
            cap_failure_code(false, 0.0, true, "connection_closed".into(), "x".into()),
            0
        );
        assert_eq!(cap_failure_code(true, 42.0, false, "".into(), "denied".into()), 1);
        assert_eq!(
            cap_failure_code(false, 0.0, false, "".into(), "request timeout".into()),
            0
        );
        assert_eq!(cap_failure_code(false, 0.0, false, "".into(), "boom".into()), 1);
        assert_eq!(
            cap_failure_code(false, 0.0, false, "".into(), "bööm".into()),
            -1
        );
        assert_eq!(cap_record_changed_code(-1, 1), 1);
        assert_eq!(cap_record_changed_code(1, 1), 0);
    }

    #[test]
    fn operational_decisions() {
        assert_eq!(op_state_index("running".into()), 1);
        assert_eq!(op_state_index("nope".into()), -1);
        assert_eq!(op_unresolved_code(0), 1);
        assert_eq!(op_unresolved_code(4), 0);
        assert_eq!(op_id_code(true, 512), 1);
        assert_eq!(op_id_code(true, 513), 0);
        assert_eq!(op_id_code(false, 3), 0);
        let now = 10.0 * 24.0 * 60.0 * 60.0 * 1000.0;
        // unresolved old, finished fresh, finished expired, tie by key
        let plan = op_retained_plan(
            vec![1, 5, 6, 5, 5],
            vec![0.0, now, 0.0, now, now],
            vec!["b".into(), "a".into(), "c".into(), "d".into(), "e".into()],
            now,
        );
        assert_eq!(plan, vec![1, 3, 4, 0]);
        assert_eq!(
            op_retained_plan(vec![9], vec![0.0], vec!["a".into()], now),
            vec![-1]
        );
        assert_eq!(op_root_apply_code(true, true, 3, false), 1);
        assert_eq!(op_root_apply_code(true, true, 3, true), 0);
        assert_eq!(op_root_apply_code(false, true, 3, false), 0);
    }
}
