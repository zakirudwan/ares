//! TranscriptStore plans from `lib/core/utils/chat_display_items.dart`:
//! display identity keys, tool-queue matching, live-tool removal, the
//! trailing-card decision, and attachment echo dedupe. Object identity, equality and paths stay Dart; only flag/index
//! batches cross (cdi batch, 331).
/// Dart trailing unmatched-tool card decision: only legacy snapshots
/// without receipt ownership get it.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_trailing_card(queue_nonempty: bool, timeline_scopes_empty: bool) -> bool {
    queue_nonempty && timeline_scopes_empty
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
        assert!(transcript_trailing_card(true, true));
        assert!(!transcript_trailing_card(true, false));
        assert!(transcript_stored_result_replace(None));
        assert!(transcript_stored_result_replace(Some(false)));
        assert!(!transcript_stored_result_replace(Some(true)));
        // cdi batch-index plans: positional only for null/empty call id.
        assert_eq!(cdi_tool_match_plan(true, 2, vec![false, false]), 1);
        assert_eq!(cdi_tool_match_plan(true, 0, vec![]), 0);
        assert_eq!(cdi_tool_match_plan(false, 2, vec![false, true]), 2);
        assert_eq!(cdi_tool_match_plan(false, 1, vec![false]), 0);
        assert_eq!(cdi_tool_match_plan(false, 1, vec![true, true]), -1);
        assert_eq!(
            cdi_live_tool_keep_plan(vec![false, false, true], vec![true, false, false]),
            vec![false, true, false]
        );
        assert_eq!(
            cdi_live_tool_keep_plan(vec![true], vec![]),
            Vec::<bool>::new()
        );
        assert_eq!(
            cdi_live_tool_keep_plan(
                vec![false, false, true, true],
                vec![false, true, false, true]
            ),
            vec![true, false, false, false]
        );
        assert_eq!(
            cdi_live_tool_keep_plan(vec![], vec![true]),
            Vec::<bool>::new()
        );
        assert_eq!(
            cdi_attachment_keep_plan(
                vec![false, true, true, true],
                vec![false, false, false, true],
                vec![false, false, true, false],
            ),
            vec![true, true, false, false]
        );
        assert_eq!(
            cdi_attachment_keep_plan(vec![true], vec![], vec![]),
            Vec::<bool>::new()
        );
    }
}

// ---- cdi batch (331): flag/code/count only, decline -1 via Dart validation ----
/// Dart gate `AuxSubagentsGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_aux_subagents_gate(conversation_only: bool, subagent_count: i64) -> i32 {
    if !conversation_only && subagent_count > 0 {
        1
    } else {
        0
    }
}
/// Dart gate `SectionKeep`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_section_keep(item_count: i64, conversation_only: bool) -> i32 {
    if item_count < 0 {
        return -1;
    }
    let _ = conversation_only;
    if item_count > 0 {
        1
    } else {
        0
    }
}
/// Dart gate `StoredIdGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_stored_id_gate(is_string: bool, nonempty: bool) -> i32 {
    if is_string && nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `QuietUserGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_quiet_user_gate(is_user: bool, is_tool: bool) -> i32 {
    if is_user && is_tool { return -1; }
    if is_user {
        1
    } else {
        0
    }
}
/// Dart gate `QuietToolGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_quiet_tool_gate(is_tool: bool, is_user: bool) -> i32 {
    if is_user && is_tool { return -1; }
    if is_tool {
        1
    } else {
        0
    }
}
/// Dart gate `QuietReceivedScope`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_quiet_received_scope(received: bool, pending_count: i64) -> i32 {
    if pending_count < 0 {
        return -1;
    }
    if !received {
        1
    } else {
        0
    }
}
/// Dart gate `TurnCountGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_turn_count_gate(is_user: bool, turn: i64) -> i32 {
    if turn < 0 {
        return -1;
    }
    if is_user {
        1
    } else {
        0
    }
}
/// Dart gate `AddAttachmentsDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_add_attachments_drop(
    failed_delivery: bool,
    suppressed: bool,
    stored_failure: bool,
) -> i32 {
    if failed_delivery || suppressed || stored_failure {
        1
    } else {
        0
    }
}
/// Dart gate `ReportRowGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_report_row_gate(is_user: bool, is_assistant: bool, has_report: bool) -> i32 {
    if (is_user || is_assistant) && has_report {
        1
    } else {
        0
    }
}
/// Dart gate `RoleDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_role_drop(is_user: bool, is_assistant: bool) -> i32 {
    if !is_user && !is_assistant {
        1
    } else {
        0
    }
}
/// Dart gate `LiveScopeDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_live_scope_drop(live_scope: bool, anchored: bool) -> i32 {
    if live_scope && !anchored {
        1
    } else {
        0
    }
}
/// Dart gate `AnchoredAssistantGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_anchored_assistant_gate(is_assistant: bool, live_scope: bool) -> i32 {
    if is_assistant && live_scope {
        1
    } else {
        0
    }
}
/// Dart gate `HasReasoningGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_has_reasoning_gate(
    is_assistant: bool,
    has_display_content: bool,
    reasoning_trim_nonempty: bool,
) -> i32 {
    if is_assistant && !has_display_content && reasoning_trim_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `EmptyRowDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_empty_row_drop(content_empty: bool, has_reasoning: bool) -> i32 {
    if content_empty && !has_reasoning {
        1
    } else {
        0
    }
}
/// Dart gate `ProducerRefGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_producer_ref_gate(filename_present: bool, is_attachment: bool) -> i32 {
    if !is_attachment {
        return -1;
    }
    if filename_present {
        1
    } else {
        0
    }
}
/// Dart gate `QuietEmittedMapGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_quiet_emitted_map_gate(quiet_row_present: bool, emitted_added: bool) -> i32 {
    if quiet_row_present && emitted_added {
        1
    } else {
        0
    }
}

/// Batch-index tool match: positional (null/empty call id in Dart) takes
/// the first queued activity; otherwise first equality flag wins.
/// Returns idx + 1 (0 = no match); -1 declines on length mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_tool_match_plan(positional: bool, queue_count: i64, tool_id_equals: Vec<bool>) -> i32 {
    if queue_count < 0 || tool_id_equals.len() as i64 != queue_count {
        return -1;
    }
    if positional {
        return if queue_count == 0 { 0 } else { 1 };
    }
    for (i, eq) in tool_id_equals.iter().enumerate() {
        if *eq {
            return i as i32 + 1;
        }
    }
    0
}

/// Batch live-tool keep: drop queued rows matching a live identity or a
/// non-null live tool id (equality computed in Dart). Length mismatch
/// declines by returning an empty vec; callers MUST validate output
/// length (Dart does) because empty is also valid for empty inputs.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_live_tool_keep_plan(
    mut identity_match: Vec<bool>,
    tool_id_match: Vec<bool>,
) -> Vec<bool> {
    if identity_match.len() != tool_id_match.len() {
        return Vec::new();
    }
    // Reuse the identity buffer in place (integrate41): one fewer
    // allocation than collect into a fresh Vec; decline above stays
    // an empty vec, checked before any mutation.
    identity_match
        .iter_mut()
        .zip(tool_id_match)
        .for_each(|(keep, tool)| *keep = !(*keep || tool));
    identity_match
}

/// Batch attachment keep: non-attachments keep; attachments keep only
/// when not echoed and not seen before (echo-before-dedup in Dart).
/// Length mismatch returns empty, which Dart length validation rejects.
#[flutter_rust_bridge::frb(sync)]
pub fn cdi_attachment_keep_plan(
    mut is_attachment: Vec<bool>,
    echoed: Vec<bool>,
    seen_before: Vec<bool>,
) -> Vec<bool> {
    if is_attachment.len() != echoed.len() || is_attachment.len() != seen_before.len() {
        return Vec::new();
    }
    // In-place reuse as above (integrate41); decline stays empty.
    is_attachment
        .iter_mut()
        .zip(echoed)
        .zip(seen_before)
        .for_each(|((keep, echo), seen)| *keep = !*keep || (!echo && !seen));
    is_attachment
}

#[cfg(test)]
mod cdi_batch_tests {
    use super::*;
    #[test]
    fn cdi_gates_match_dart_truth_tables() {
        assert_eq!(cdi_stored_id_gate(false, false), 0);
        assert_eq!(cdi_stored_id_gate(false, true), 0);
        assert_eq!(cdi_stored_id_gate(true, false), 0);
        assert_eq!(cdi_stored_id_gate(true, true), 1);
        assert_eq!(cdi_quiet_user_gate(false, false), 0);
        assert_eq!(cdi_quiet_user_gate(false, true), 0);
        assert_eq!(cdi_quiet_user_gate(true, false), 1);
        assert_eq!(cdi_quiet_user_gate(true, true), -1);
        assert_eq!(cdi_quiet_tool_gate(false, false), 0);
        assert_eq!(cdi_quiet_tool_gate(false, true), 0);
        assert_eq!(cdi_quiet_tool_gate(true, false), 1);
        assert_eq!(cdi_quiet_tool_gate(true, true), -1);
        assert_eq!(cdi_add_attachments_drop(false, false, false), 0);
        assert_eq!(cdi_add_attachments_drop(false, false, true), 1);
        assert_eq!(cdi_add_attachments_drop(false, true, false), 1);
        assert_eq!(cdi_add_attachments_drop(false, true, true), 1);
        assert_eq!(cdi_add_attachments_drop(true, false, false), 1);
        assert_eq!(cdi_add_attachments_drop(true, false, true), 1);
        assert_eq!(cdi_add_attachments_drop(true, true, false), 1);
        assert_eq!(cdi_add_attachments_drop(true, true, true), 1);
        assert_eq!(cdi_report_row_gate(false, false, false), 0);
        assert_eq!(cdi_report_row_gate(false, false, true), 0);
        assert_eq!(cdi_report_row_gate(false, true, false), 0);
        assert_eq!(cdi_report_row_gate(false, true, true), 1);
        assert_eq!(cdi_report_row_gate(true, false, false), 0);
        assert_eq!(cdi_report_row_gate(true, false, true), 1);
        assert_eq!(cdi_report_row_gate(true, true, false), 0);
        assert_eq!(cdi_report_row_gate(true, true, true), 1);
        assert_eq!(cdi_role_drop(false, false), 1);
        assert_eq!(cdi_role_drop(false, true), 0);
        assert_eq!(cdi_role_drop(true, false), 0);
        assert_eq!(cdi_role_drop(true, true), 0);
        assert_eq!(cdi_live_scope_drop(false, false), 0);
        assert_eq!(cdi_live_scope_drop(false, true), 0);
        assert_eq!(cdi_live_scope_drop(true, false), 1);
        assert_eq!(cdi_live_scope_drop(true, true), 0);
        assert_eq!(cdi_anchored_assistant_gate(false, false), 0);
        assert_eq!(cdi_anchored_assistant_gate(false, true), 0);
        assert_eq!(cdi_anchored_assistant_gate(true, false), 0);
        assert_eq!(cdi_anchored_assistant_gate(true, true), 1);
        assert_eq!(cdi_has_reasoning_gate(false, false, false), 0);
        assert_eq!(cdi_has_reasoning_gate(false, false, true), 0);
        assert_eq!(cdi_has_reasoning_gate(false, true, false), 0);
        assert_eq!(cdi_has_reasoning_gate(false, true, true), 0);
        assert_eq!(cdi_has_reasoning_gate(true, false, false), 0);
        assert_eq!(cdi_has_reasoning_gate(true, false, true), 1);
        assert_eq!(cdi_has_reasoning_gate(true, true, false), 0);
        assert_eq!(cdi_has_reasoning_gate(true, true, true), 0);
        assert_eq!(cdi_empty_row_drop(false, false), 0);
        assert_eq!(cdi_empty_row_drop(false, true), 0);
        assert_eq!(cdi_empty_row_drop(true, false), 1);
        assert_eq!(cdi_empty_row_drop(true, true), 0);
        assert_eq!(cdi_producer_ref_gate(false, false), -1);
        assert_eq!(cdi_producer_ref_gate(false, true), 0);
        assert_eq!(cdi_producer_ref_gate(true, false), -1);
        assert_eq!(cdi_producer_ref_gate(true, true), 1);
        assert_eq!(cdi_quiet_emitted_map_gate(false, false), 0);
        assert_eq!(cdi_quiet_emitted_map_gate(false, true), 0);
        assert_eq!(cdi_quiet_emitted_map_gate(true, false), 0);
        assert_eq!(cdi_quiet_emitted_map_gate(true, true), 1);
    }
}
