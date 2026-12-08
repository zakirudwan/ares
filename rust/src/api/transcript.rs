//! TranscriptStore plans from `lib/core/utils/chat_display_items.dart`:
//! display identity keys, tool-queue matching, live-tool removal, the
//! trailing-card decision, and attachment echo dedupe. Object identity
//! (identityHashCode, Map.identity scopes) stays Dart; anonymous rows
//! return None so Dart keeps its local identity.
use serde_json::Value;

/// Dart tool-result queue match: a missing/empty call id takes the first
/// queued activity, otherwise the first with that tool id. -1 = no match.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_tool_match_plan(call_id_json: String, queue_tool_ids_json: String) -> Option<i32> {
    let call_id: Value = serde_json::from_str(&call_id_json).ok()?;
    let queue: Value = serde_json::from_str(&queue_tool_ids_json).ok()?;
    let queue = queue.as_array()?;
    if call_id.is_null() || call_id.as_str() == Some("") {
        return Some(if queue.is_empty() { -1 } else { 0 });
    }
    for (i, tool_id) in queue.iter().enumerate() {
        if *tool_id == call_id {
            return Some(i as i32);
        }
    }
    Some(-1)
}

/// Dart live-tool queue removal: indexes to keep. A queued activity is
/// removed when a live tool shares its identity, or both share a non-null
/// tool id. Rows are identity/tool_id pairs for queue and live lists.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_live_tool_keep_plan(queue_json: String, live_json: String) -> Option<String> {
    let queue: Value = serde_json::from_str(&queue_json).ok()?;
    let live: Value = serde_json::from_str(&live_json).ok()?;
    let live = live.as_array()?;
    let mut keep: Vec<Value> = Vec::new();
    for (i, activity) in queue.as_array()?.iter().enumerate() {
        let removed = live.iter().any(|tool| {
            tool.get("identity") == activity.get("identity")
                || (tool.get("tool_id").is_some_and(|t| !t.is_null())
                    && tool.get("tool_id") == activity.get("tool_id"))
        });
        if !removed {
            keep.push(Value::from(i));
        }
    }
    Some(Value::Array(keep).to_string())
}

/// Dart trailing unmatched-tool card decision: only legacy snapshots
/// without receipt ownership get it.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_trailing_card(queue_nonempty: bool, timeline_scopes_empty: bool) -> bool {
    queue_nonempty && timeline_scopes_empty
}

/// Dart final attachment echo dedupe: indexes to keep. Attachment items
/// whose path was echoed in assistant prose drop; duplicate attachment
/// paths keep only the first. Rows: kind (attachment/other), path.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_attachment_keep_plan(items_json: String, echoed_paths_json: String) -> Option<String> {
    let items: Value = serde_json::from_str(&items_json).ok()?;
    let echoed: Value = serde_json::from_str(&echoed_paths_json).ok()?;
    let echoed = echoed.as_array()?;
    let mut delivered: Vec<&Value> = Vec::new();
    let mut keep: Vec<Value> = Vec::new();
    for (i, item) in items.as_array()?.iter().enumerate() {
        if item.get("kind").and_then(Value::as_str) != Some("attachment") {
            keep.push(Value::from(i));
            continue;
        }
        let path = item.get("path")?;
        if !echoed.contains(path) && !delivered.contains(&path) {
            delivered.push(path);
            keep.push(Value::from(i));
        }
    }
    Some(Value::Array(keep).to_string())
}

/// Dart stored-result-by-id retention: a later result replaces the stored
/// one unless the stored one is a failure.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_stored_result_replace(stored_is_failure: Option<bool>) -> bool {
    stored_is_failure != Some(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn transcript_plans_match_dart() {
        assert_eq!(
            transcript_tool_match_plan("null".into(), r#"["a","b"]"#.into()),
            Some(0)
        );
        assert_eq!(
            transcript_tool_match_plan(r#""""#.into(), "[]".into()),
            Some(-1)
        );
        assert_eq!(
            transcript_tool_match_plan(r#""b""#.into(), r#"["a","b"]"#.into()),
            Some(1)
        );
        assert_eq!(
            transcript_tool_match_plan(r#""z""#.into(), r#"["a"]"#.into()),
            Some(-1)
        );
        let queue = r#"[{"identity":"i1","tool_id":"t1"},{"identity":"i2","tool_id":null},{"identity":"i3","tool_id":"t3"}]"#;
        let live = r#"[{"identity":"x","tool_id":"t1"},{"identity":"i3","tool_id":null}]"#;
        assert_eq!(
            transcript_live_tool_keep_plan(queue.into(), live.into()).as_deref(),
            Some("[1]")
        );
        assert!(transcript_trailing_card(true, true));
        assert!(!transcript_trailing_card(true, false));
        let items = r#"[{"kind":"row"},{"kind":"attachment","path":"/a"},{"kind":"attachment","path":"/a"},{"kind":"attachment","path":"/b"}]"#;
        assert_eq!(
            transcript_attachment_keep_plan(items.into(), r#"["/b"]"#.into()).as_deref(),
            Some("[0,1]")
        );
        assert!(transcript_stored_result_replace(None));
        assert!(transcript_stored_result_replace(Some(false)));
        assert!(!transcript_stored_result_replace(Some(true)));
    }
}
