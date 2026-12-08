//! Session listing classification and project filter plans from
//! `lib/core/utils/session_sources.dart` and
//! `lib/core/utils/project_session_filter.dart`.
//!
//! Session objects stay Dart; Dart keeps the original logic as
//! fallback. The filter plan declines on non-ASCII text so Dart
//! keeps Unicode trim/lowercase semantics.

/// Dart `isInternalListingSession`: `show_code` is -1 unknown,
/// 0 false, 1 true. Returns 1 internal, 0 not.
#[flutter_rust_bridge::frb(sync)]
pub fn session_is_internal_listing(source: String, show_code: i32) -> i32 {
    let internal = matches!(source.as_str(), "oneshot" | "kanban" | "tool")
        || (source == "subagent" && show_code == 0);
    i32::from(internal)
}

/// Dart `isLegacyCronSessionId`:
/// `^cron_[A-Za-z0-9][A-Za-z0-9._-]*_\d{8}_\d{6}$`.
#[flutter_rust_bridge::frb(sync)]
pub fn session_is_legacy_cron_id(id: String) -> bool {
    legacy_cron_id(&id)
}

fn legacy_cron_id(id: &str) -> bool {
    let Some(rest) = id.strip_prefix("cron_") else {
        return false;
    };
    let bytes = rest.as_bytes();
    // Shortest: 1 + 1 + 8 + 1 + 6 = 17 chars after the prefix.
    if bytes.len() < 17 {
        return false;
    }
    let (head, tail) = bytes.split_at(bytes.len() - 16);
    // tail is `_dddddddd_dddddd`.
    if tail[0] != b'_' || tail[9] != b'_' {
        return false;
    }
    if !tail[1..9].iter().all(u8::is_ascii_digit)
        || !tail[10..16].iter().all(u8::is_ascii_digit)
    {
        return false;
    }
    if !head[0].is_ascii_alphanumeric() {
        return false;
    }
    head[1..]
        .iter()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
}

/// Dart `isCronSession`; empty `lineage` means null (never legacy).
#[flutter_rust_bridge::frb(sync)]
pub fn session_is_cron(source: String, id: String, lineage: String) -> bool {
    source == "cron" || legacy_cron_id(&id) || legacy_cron_id(&lineage)
}

/// Dart `isMachineSession`; empty `lineage` means null.
#[flutter_rust_bridge::frb(sync)]
pub fn session_is_machine(source: String, id: String, lineage: String) -> bool {
    matches!(source.as_str(), "cron" | "kanban" | "oneshot")
        || legacy_cron_id(&id)
        || legacy_cron_id(&lineage)
}

/// Dart `filterProjectSessions` kept indices in server order.
/// `[-1]` declines (non-ASCII query or field); Dart then runs the
/// original. Untitled cron shells are always hidden.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn project_session_filter_plan(
    query: String,
    titles: Vec<String>,
    previews: Vec<String>,
    ids: Vec<String>,
    models: Vec<String>,
    shells: Vec<bool>,
) -> Vec<i32> {
    let fields = [&titles, &previews, &ids, &models];
    if !query.is_ascii()
        || fields
            .iter()
            .any(|list| list.iter().any(|value| !value.is_ascii()))
    {
        return vec![-1];
    }
    let needle = query
        .trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}')
        .to_ascii_lowercase();
    let mut kept = Vec::new();
    for index in 0..titles.len() {
        if shells.get(index).copied().unwrap_or(false) {
            continue;
        }
        let matches = needle.is_empty()
            || fields.iter().any(|list| {
                list.get(index)
                    .is_some_and(|value| value.to_ascii_lowercase().contains(&needle))
            });
        if matches {
            kept.push(index as i32);
        }
    }
    kept
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn listing_and_machine_match_dart() {
        assert_eq!(session_is_internal_listing("tool".into(), -1), 1);
        assert_eq!(session_is_internal_listing("subagent".into(), -1), 0);
        assert_eq!(session_is_internal_listing("subagent".into(), 0), 1);
        assert_eq!(session_is_internal_listing("subagent".into(), 1), 0);
        assert_eq!(session_is_internal_listing("cron".into(), 0), 0);
        assert!(session_is_legacy_cron_id(
            "cron_job-1.x_20261208_123456".into()
        ));
        assert!(!session_is_legacy_cron_id("cron__20261208_123456".into()));
        assert!(!session_is_legacy_cron_id("cron_a_2026128_123456".into()));
        assert!(!session_is_legacy_cron_id("cron_a_20261208_12345".into()));
        assert!(session_is_cron("chat".into(), "x".into(), "cron_a_20261208_123456".into()));
        assert!(session_is_machine("kanban".into(), "x".into(), String::new()));
        assert!(!session_is_machine("chat".into(), "x".into(), String::new()));
    }

    #[test]
    fn filter_plan_matches_dart() {
        let plan = project_session_filter_plan(
            " Hello ".into(),
            vec!["Say hello".into(), "Other".into(), "hello shell".into()],
            vec![String::new(), "HELLO there".into(), String::new()],
            vec!["a".into(), "b".into(), "c".into()],
            vec!["m".into(), "m".into(), "m".into()],
            vec![false, false, true],
        );
        assert_eq!(plan, vec![0, 1]);
        let blank = project_session_filter_plan(
            "  ".into(),
            vec!["a".into(), "b".into()],
            vec![String::new(), String::new()],
            vec!["a".into(), "b".into()],
            vec!["m".into(), "m".into()],
            vec![false, true],
        );
        assert_eq!(blank, vec![0]);
        let decline = project_session_filter_plan(
            "héllo".into(),
            vec!["a".into()],
            vec![String::new()],
            vec!["a".into()],
            vec!["m".into()],
            vec![false],
        );
        assert_eq!(decline, vec![-1]);
    }
}
