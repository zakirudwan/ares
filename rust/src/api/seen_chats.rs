//! Seen-chats unread decisions.
//!
//! Dart keeps SharedPreferences, the session objects and the
//! original logic as fallback. Only the source classification,
//! unread decision and trim plan move.

const LOCAL_SOURCES: &[&str] = &[
    "acp", "cli", "codex", "desktop", "gateway", "kanban", "local", "oneshot", "tui",
];
const MACHINE_SOURCES: &[&str] = &["acp", "cron", "kanban", "oneshot", "subagent", "tool"];
const SLACK_SECONDS: f64 = 1.0;

/// 1 external source, 0 not, -1 decline non-ASCII so Dart
/// keeps its Unicode trim and lowercase semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn seen_external_source_code(source: String) -> i32 {
    if !source.is_ascii() {
        return -1;
    }
    let id = source.trim().to_ascii_lowercase();
    if !id.is_empty()
        && id != "unknown"
        && !LOCAL_SOURCES.contains(&id.as_str())
        && !MACHINE_SOURCES.contains(&id.as_str())
    {
        1
    } else {
        0
    }
}

/// Unread decision mirroring NgSeenChats.isUnread exactly,
/// including NaN comparison behaviour. Dart passes the
/// external-source and set-membership facts it already holds.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn seen_unread_code(
    marked_unread: bool,
    last_active: f64,
    started_at: f64,
    last_read_at: Option<f64>,
    looked: Option<f64>,
    since: f64,
    unread: bool,
    external: bool,
    left_running: bool,
) -> i32 {
    if marked_unread {
        return 1;
    }
    let activity = if last_active > 0.0 {
        last_active
    } else {
        started_at
    };
    if let Some(shared) = last_read_at {
        if shared.is_finite() && shared >= 0.0 {
            if shared > 0.0 {
                if let Some(looked) = looked {
                    if activity <= looked + SLACK_SECONDS {
                        return 0;
                    }
                }
            }
            return i32::from(unread || activity > shared);
        }
    }
    if unread {
        return 1;
    }
    let last_look = looked.unwrap_or(since);
    if activity <= 0.0 || activity <= last_look + SLACK_SECONDS {
        return 0;
    }
    i32::from(!external || left_running)
}

/// Indices of the oldest entries to drop so at most max
/// remain. Declines with [-1] on a tie at the cut boundary
/// or non-finite values, since Dart sort is not stable.
#[flutter_rust_bridge::frb(sync)]
pub fn seen_trim_plan(values: Vec<f64>, max: i32) -> Vec<i32> {
    if max < 0 || values.iter().any(|v| !v.is_finite()) {
        return vec![-1];
    }
    let excess = values.len().saturating_sub(max as usize);
    if excess == 0 {
        return Vec::new();
    }
    let mut order: Vec<usize> = (0..values.len()).collect();
    order.sort_by(|a, b| values[*a].total_cmp(&values[*b]));
    if excess < order.len() && values[order[excess - 1]] == values[order[excess]] {
        return vec![-1];
    }
    order[..excess].iter().map(|i| *i as i32).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn seen_chats_matches_dart() {
        assert_eq!(seen_external_source_code("telegram".into()), 1);
        assert_eq!(seen_external_source_code(" CLI ".into()), 0);
        assert_eq!(seen_external_source_code("cron".into()), 0);
        assert_eq!(seen_external_source_code("unknown".into()), 0);
        assert_eq!(seen_external_source_code("".into()), 0);
        assert_eq!(seen_external_source_code("télég".into()), -1);
        // marked unread wins
        assert_eq!(
            seen_unread_code(true, 0.0, 0.0, None, None, 10.0, false, true, false),
            1
        );
        // shared watermark, local look outranks
        assert_eq!(
            seen_unread_code(false, 100.0, 0.0, Some(50.0), Some(100.0), 0.0, true, false, false),
            0
        );
        // shared zero is explicit mark-unread
        assert_eq!(
            seen_unread_code(false, 100.0, 0.0, Some(0.0), Some(100.0), 0.0, false, false, false),
            1
        );
        // no watermark, external and not left running
        assert_eq!(
            seen_unread_code(false, 100.0, 0.0, None, None, 0.0, false, true, false),
            0
        );
        assert_eq!(
            seen_unread_code(false, 100.0, 0.0, None, None, 0.0, false, true, true),
            1
        );
        // within slack of last look
        assert_eq!(
            seen_unread_code(false, 100.5, 0.0, None, Some(100.0), 0.0, false, false, false),
            0
        );
        assert_eq!(seen_trim_plan(vec![3.0, 1.0, 2.0], 2), vec![1]);
        assert_eq!(seen_trim_plan(vec![1.0, 2.0], 2), Vec::<i32>::new());
        assert_eq!(seen_trim_plan(vec![1.0, 1.0, 2.0], 2), vec![-1]);
        assert_eq!(seen_trim_plan(vec![f64::NAN], 0), vec![-1]);
    }
}
