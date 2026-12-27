//! Port of `toolActivityUpdateIndex` and `latestKnownToolActivity`
//! in `lib/core/models/gateway_activity.dart`.
//!
//! A late ID can identify the sole active anonymous call, never a new
//! start or one of several same-name calls. Non-ASCII names return -2
//! so Dart keeps its Unicode `toLowerCase` semantics.

#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn tool_activity_update_index(
    tool_ids: Vec<String>,
    has_tool_id: Vec<bool>,
    names: Vec<String>,
    is_terminal: Vec<bool>,
    update_tool_id: String,
    update_name: String,
    update_is_running: bool,
    event_type: String,
) -> i32 {
    if update_tool_id.is_empty() {
        return -1;
    }
    for (i, id) in tool_ids.iter().enumerate() {
        if has_tool_id.get(i).copied().unwrap_or(false) && id == &update_tool_id {
            return i as i32;
        }
    }
    if event_type == "tool.start" || update_is_running {
        return -1;
    }
    if !update_name.is_ascii() || names.iter().any(|n| !n.is_ascii()) {
        return -2;
    }
    let mut candidate: i32 = -1;
    let mut count = 0;
    for (i, name) in names.iter().enumerate() {
        if !is_terminal.get(i).copied().unwrap_or(false)
            && name.eq_ignore_ascii_case(&update_name)
        {
            candidate = i as i32;
            count += 1;
            if count >= 2 {
                break;
            }
        }
    }
    if count == 1
        && !has_tool_id
            .get(candidate as usize)
            .copied()
            .unwrap_or(false)
    {
        candidate
    } else {
        -1
    }
}

/// Index of the most recent evidenced time, ties to the later row,
/// or -1 when no row has a known time.
#[flutter_rust_bridge::frb(sync)]
pub fn latest_known_tool_activity_index(times_ms: Vec<i64>, has_time: Vec<bool>) -> i32 {
    let mut latest: i32 = -1;
    let mut latest_ms: i64 = 0;
    for (i, at) in times_ms.iter().enumerate() {
        if has_time.get(i).copied().unwrap_or(false) && (latest < 0 || *at >= latest_ms) {
            latest = i as i32;
            latest_ms = *at;
        }
    }
    latest
}

#[cfg(test)]
mod tests {
    use super::*;

    #[allow(clippy::too_many_arguments)]
    fn update(
        ids: Vec<&str>,
        has: Vec<bool>,
        names: Vec<&str>,
        terminal: Vec<bool>,
        uid: &str,
        uname: &str,
        running: bool,
        event: &str,
    ) -> i32 {
        tool_activity_update_index(
            ids.into_iter().map(String::from).collect(),
            has,
            names.into_iter().map(String::from).collect(),
            terminal,
            uid.into(),
            uname.into(),
            running,
            event.into(),
        )
    }

    #[test]
    fn golden_update_index() {
        // Known id wins wherever it sits.
        assert_eq!(
            update(vec!["a", "b"], vec![true, true], vec!["x", "y"], vec![false, true], "b", "y", false, "tool.progress"),
            1
        );
        // Sole anonymous same-name active call takes the late id.
        assert_eq!(
            update(vec![""], vec![false], vec!["Read"], vec![false], "late", "read", false, "tool.progress"),
            0
        );
        // Never a new start or a running update.
        assert_eq!(
            update(vec![""], vec![false], vec!["read"], vec![false], "late", "read", false, "tool.start"),
            -1
        );
        assert_eq!(
            update(vec![""], vec![false], vec!["read"], vec![false], "late", "read", true, "tool.progress"),
            -1
        );
        // Two same-name candidates, terminal candidate, named candidate.
        assert_eq!(
            update(vec!["", ""], vec![false, false], vec!["read", "read"], vec![false, false], "late", "read", false, "tool.progress"),
            -1
        );
        assert_eq!(
            update(vec![""], vec![false], vec!["read"], vec![true], "late", "read", false, "tool.progress"),
            -1
        );
        assert_eq!(
            update(vec!["other"], vec![true], vec!["read"], vec![false], "late", "read", false, "tool.progress"),
            -1
        );
        // No update id, and non-ASCII falls back to Dart.
        assert_eq!(
            update(vec![""], vec![false], vec!["read"], vec![false], "", "read", false, "tool.progress"),
            -1
        );
        assert_eq!(
            update(vec![""], vec![false], vec!["réad"], vec![false], "late", "réad", false, "tool.progress"),
            -2
        );
        // Pin A: casing both ways, two candidates diff casing, terminal+active.
        assert_eq!(update(vec![""], vec![false], vec!["read"], vec![false], "late", "READ", false, "tool.progress"), 0);
        assert_eq!(update(vec!["", ""], vec![false, false], vec!["Read", "READ"], vec![false, false], "late", "read", false, "tool.progress"), -1);
        assert_eq!(update(vec!["", ""], vec![false, false], vec!["READ", "Read"], vec![true, false], "late", "read", false, "tool.progress"), 1);
        // ASCII neighbours are not case pairs.
        assert_eq!(update(vec![""], vec![false], vec!["["], vec![false], "late", "{", false, "tool.progress"), -1);
        assert_eq!(update(vec![""], vec![false], vec!["@"], vec![false], "late", "`", false, "tool.progress"), -1);
        assert_eq!(update(vec![""], vec![false], vec!["A["], vec![false], "late", "a{", false, "tool.progress"), -1);
        assert_eq!(update(vec![""], vec![false], vec!["a1"], vec![false], "late", "A1", false, "tool.progress"), 0);
    }

    #[test]
    fn pin_precedence_and_boundaries() {
        // Pin B exact-case: empty id beats known-id.
        assert_eq!(update(vec![""], vec![true], vec!["read"], vec![false], "", "read", false, "tool.progress"), -1);
        // Known-id beats start/running/non-ASCII.
        assert_eq!(update(vec!["b", ""], vec![true, false], vec!["réad", "read"], vec![false, false], "b", "réad", true, "tool.start"), 0);
        // Unknown + start/running + non-ASCII is -1, not -2.
        assert_eq!(update(vec![""], vec![false], vec!["réad"], vec![false], "late", "réad", false, "tool.start"), -1);
        assert_eq!(update(vec![""], vec![false], vec!["réad"], vec![false], "late", "réad", true, "tool.progress"), -1);
        // Non-ASCII scan is full: two early matches + non-ASCII last -> -2.
        assert_eq!(update(vec!["", "", ""], vec![false, false, false], vec!["read", "read", "réad"], vec![false, false, false], "late", "read", false, "tool.progress"), -2);
        // Sole match + non-ASCII terminal at end -> -2.
        assert_eq!(update(vec!["", ""], vec![false, false], vec!["read", "réad"], vec![false, true], "late", "read", false, "tool.progress"), -2);
        // Event type exact.
        assert_eq!(update(vec![""], vec![false], vec!["read"], vec![false], "late", "read", false, "Tool.Start"), 0);
        assert_eq!(update(vec![""], vec![false], vec!["read"], vec![false], "late", "read", false, "tool.start "), 0);
        // Known-id case-sensitive, duplicate known first wins.
        assert_eq!(update(vec!["B"], vec![true], vec!["x"], vec![false], "b", "read", false, "tool.progress"), -1);
        assert_eq!(update(vec!["b", "b"], vec![true, true], vec!["x", "y"], vec![false, false], "b", "y", false, "tool.progress"), 0);
        // Ragged vecs, empty name, sole match last.
        assert_eq!(update(vec![], vec![], vec!["x", "read"], vec![false], "late", "read", false, "tool.progress"), 1);
        assert_eq!(update(vec![""], vec![false], vec![""], vec![false], "late", "", false, "tool.progress"), 0);
        assert_eq!(update(vec!["", "", ""], vec![false, false, false], vec!["x", "y", "read"], vec![false, false, false], "late", "read", false, "tool.progress"), 2);
        // Known-id beyond names length (ragged) still wins.
        assert_eq!(update(vec!["x", "b"], vec![true, true], vec!["read"], vec![false], "b", "read", false, "tool.progress"), 1);
    }

    #[test]
    fn golden_latest_index() {
        assert_eq!(latest_known_tool_activity_index(vec![], vec![]), -1);
        assert_eq!(latest_known_tool_activity_index(vec![5, 9], vec![false, false]), -1);
        // Ties go to the later row, order otherwise irrelevant.
        assert_eq!(latest_known_tool_activity_index(vec![9, 9, 3], vec![true, true, true]), 1);
        assert_eq!(latest_known_tool_activity_index(vec![3, 9, 9], vec![true, false, true]), 2);
    }
}
