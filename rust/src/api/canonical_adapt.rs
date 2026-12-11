//! Pure decisions from `canonical_wire.dart` adapt/revision paths. Only
//! flags, codes and counts cross the bridge; ids, payloads, tokens and
//! secrets stay in Dart, which keeps every map and side effect.

/// Decision code for ca_value_route.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_value_route(is_map: bool) -> i64 {
    if is_map { 0 } else { 1 }
}
/// Decision code for ca_revision_apply.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_revision_apply(session_string: bool, revision_int: bool, mutation: bool, has_current: bool, current: i64, revision: i64) -> bool {
    session_string && revision_int && (!mutation || revision >= if has_current { current } else { -1 })
}
/// Decision code for ca_adapt_route.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_adapt_route(mutation: bool, snapshot: bool, clarify: bool) -> i64 {
    if mutation { 0 } else if snapshot { 1 } else if clarify { 2 } else { 3 }
}
/// Decision code for ca_snapshot_return.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_snapshot_return(prompts_empty: bool) -> bool {
    prompts_empty
}
/// Decision code for ca_open_requests_code.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_open_requests_code(is_list: bool) -> i64 {
    if is_list { 0 } else { 1 }
}
/// Decision code for ca_receipt_retire.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_receipt_retire(revision_int: bool) -> bool {
    revision_int
}
/// Decision code for ca_confirmation_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_confirmation_keep(op_model: bool, status_confirmation: bool, confirm_string: bool) -> bool {
    op_model && status_confirmation && confirm_string
}
/// Decision code for ca_receipt_shape_code.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_receipt_shape_code(op_model: bool, status_confirmation: bool, confirm_string: bool, op_branch: bool, status_deferred: bool, op_reasoning: bool) -> i64 {
    if op_model && status_confirmation && confirm_string { 0 } else if op_branch { 1 } else if op_model && status_deferred { 2 } else if op_reasoning { 3 } else { 4 }
}
/// Decision code for ca_clarify_shape_first.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_clarify_shape_first(adapt_shape_present: bool) -> bool {
    adapt_shape_present
}
/// Decision code for ca_run_adopt.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_run_adopt(error_present: bool, live: bool) -> bool {
    !error_present && live
}
/// Decision code for ca_run_retry.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_run_retry(error_present: bool, live: bool, retryable: bool) -> bool {
    error_present && live && retryable
}
/// Decision code for ca_run_failed.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_run_failed(error_present: bool) -> bool {
    error_present
}
/// Decision code for ca_run_adapted_reply.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_run_adapted_reply(identical: bool) -> i64 {
    if identical { 0 } else { 1 }
}
/// Decision code for ca_confirmed_apply.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_confirmed_apply(has_confirmation: bool, confirm_flag: bool, already_sent: bool) -> bool {
    has_confirmation && (confirm_flag || already_sent)
}
/// Decision code for ca_mutation_action_code.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_mutation_action_code(retained: bool, has_revision: bool, with_generation: bool, has_generation: bool) -> i64 {
    if retained { 0 } else if !has_revision { 1 } else if with_generation && !has_generation { 2 } else { 3 }
}
/// Decision code for ca_mutation_prune.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_mutation_prune(same_key: bool, same_owner: bool) -> bool {
    !same_key && same_owner
}
/// Decision code for ca_note_event_route.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_note_event_route(session_present: bool, revision_int: bool, event_code: i64, same_session: bool, has_current: bool, current: i64, revision: i64) -> i64 {
    if !session_present || !revision_int { 0 } else if event_code == 1 { 1 } else if event_code == 2 && same_session && revision > if has_current { current } else { -1 } { 2 } else { 3 }
}
/// Decision code for ca_note_confirmation.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_note_confirmation(is_updated: bool, op_model: bool, status_confirmation: bool, confirm_string: bool, payload_map: bool) -> bool {
    is_updated && op_model && status_confirmation && confirm_string && payload_map
}
/// Decision code for ca_snapshot_row_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_snapshot_row_keep(raw_map: bool, kind_string: bool, id_string: bool, generation_int: bool, kind_known: bool) -> bool {
    raw_map && kind_string && id_string && generation_int && kind_known
}
/// Decision code for ca_snapshot_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_snapshot_gate(session_string: bool, prompts_list: bool) -> bool {
    session_string && prompts_list
}
/// Decision code for ca_prompt_event_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_prompt_event_keep(type_known: bool, session_present: bool, id_string: bool, generation_int: bool) -> bool {
    type_known && session_present && id_string && generation_int
}
/// Decision code for ca_settle_prompt_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_settle_prompt_keep(type_settled: bool, id_string: bool, removed: bool) -> bool {
    type_settled && id_string && removed
}
/// Decision code for ca_failure_apply.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_failure_apply(op_present: bool, reason_string: bool) -> bool {
    op_present && reason_string
}
/// Decision code for ca_failure_revision_apply.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_failure_revision_apply(revision_int: bool, has_current: bool, current: i64, revision: i64) -> bool {
    revision_int && revision > if has_current { current } else { -1 }
}
/// Decision code for ca_retryable_fence.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_retryable_fence(op_value_pick: bool, data_map: bool, revision_int: bool, reason_known: bool) -> bool {
    op_value_pick && data_map && revision_int && reason_known
}
/// Decision code for ca_create_room_plumbing.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_create_room_plumbing(room_plumbing_true: bool) -> bool {
    room_plumbing_true
}
/// Decision code for ca_create_reasoning.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_create_reasoning(effort_string: bool, effort_empty: bool) -> bool {
    effort_string && !effort_empty
}
/// Decision code for ca_create_tier_code.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_create_tier_code(picked_string: bool, picked_empty: bool, fast_true: bool, fast_false: bool) -> i64 {
    if picked_string && !picked_empty { 0 } else if fast_true { 1 } else if fast_false { 2 } else { 3 }
}
/// Decision code for ca_create_cwd_explicit_drop.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_create_cwd_explicit_drop(is_bool: bool) -> bool {
    !is_bool
}
/// Decision code for ca_create_unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_create_unsupported(count: i64) -> bool {
    count > 0
}
/// Decision code for ca_create_source_gui.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_create_source_gui(known_source: bool) -> bool {
    !known_source
}
/// Decision code for ca_prompt_response_stale.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_prompt_response_stale(has_prompt: bool, has_id: bool, kind_matches: bool, requested_string: bool, session_matches: bool, generation_matches: bool) -> bool {
    !has_prompt || !has_id || !kind_matches || (requested_string && !session_matches) || !generation_matches
}
/// Decision code for ca_prompt_value_code.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_prompt_value_code(approval: bool, value_string: bool) -> i64 {
    if approval || value_string { 0 } else { 1 }
}
/// Decision code for ca_bot_delivery_route.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_bot_delivery_route(has_from: bool, profile_empty: bool) -> i64 {
    if !has_from { 0 } else if profile_empty { 1 } else { 2 }
}
/// Decision code for ca_bot_stamp.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_bot_stamp(message_string: bool, handle_ok: bool, connection_ok: bool) -> bool {
    message_string && handle_ok && connection_ok
}
/// Decision code for ca_forget_remove.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_forget_remove(same_request: bool) -> bool {
    same_request
}
/// Decision code for ca_settle_confirmation.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_settle_confirmation(op_model: bool, payload_map: bool, confirm_string: bool, token_matches: bool) -> bool {
    op_model && payload_map && confirm_string && token_matches
}
/// Decision code for ca_retire_superseded.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_retire_superseded(same_owner: bool, op_value: bool, expected: i64, revision: i64) -> bool {
    same_owner && op_value && expected < revision
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn revision_plan() {
        assert!(ca_revision_apply(true, true, false, true, 9, 3));
        assert!(ca_revision_apply(true, true, true, true, 9, 9));
        assert!(!ca_revision_apply(true, true, true, true, 9, 8));
        assert!(ca_revision_apply(true, true, true, false, 0, -1));
        assert!(!ca_revision_apply(false, true, false, false, 0, 1));
        assert_eq!(ca_adapt_route(false, false, true), 2);
    }
    #[test]
    fn receipt_and_run() {
        assert_eq!(ca_receipt_shape_code(true, true, true, true, true, true), 0);
        assert_eq!(ca_receipt_shape_code(false, false, false, true, false, false), 1);
        assert_eq!(ca_receipt_shape_code(true, false, false, false, true, false), 2);
        assert!(ca_run_retry(true, true, true));
        assert!(!ca_confirmed_apply(true, false, false));
        assert_eq!(ca_mutation_action_code(false, true, true, false), 2);
        assert_eq!(ca_note_event_route(true, true, 2, true, true, 4, 5), 2);
    }

    // Brute force: every flag combination of the 27 wired
    // decisions against the Dart originals they replace.
    fn flags(n: u32, bits: u32) -> Vec<bool> {
        (0..n).map(|i| bits >> i & 1 == 1).collect()
    }

    #[test]
    fn wired_decisions_brute_force() {
        for bits in 0..64u32 {
            let f = flags(6, bits);
            assert_eq!(ca_run_adopt(f[0], f[1]), !f[0] && f[1], "{bits}");
            assert_eq!(ca_run_retry(f[0], f[1], f[2]), f[0] && f[1] && f[2], "{bits}");
            assert_eq!(ca_run_failed(f[0]), f[0], "{bits}");
            assert_eq!(ca_run_adapted_reply(f[0]), if f[0] { 0 } else { 1 }, "{bits}");
            assert_eq!(
                ca_confirmed_apply(f[0], f[1], f[2]),
                f[0] && (f[1] || f[2]),
                "{bits}"
            );
            assert_eq!(
                ca_settle_prompt_keep(f[0], f[1], f[2]),
                f[0] && f[1] && f[2],
                "{bits}"
            );
            assert_eq!(
                ca_prompt_response_stale(f[0], f[1], f[2], f[3], f[4], f[5]),
                !f[0] || !f[1] || !f[2] || (f[3] && !f[4]) || !f[5],
                "{bits}"
            );
            assert_eq!(
                ca_prompt_value_code(f[0], f[1]),
                if f[0] || f[1] { 0 } else { 1 },
                "{bits}"
            );
            assert_eq!(ca_mutation_prune(f[0], f[1]), !f[0] && f[1], "{bits}");
            assert_eq!(
                ca_mutation_action_code(f[0], f[1], f[2], f[3]),
                if f[0] {
                    0
                } else if !f[1] {
                    1
                } else if f[2] && !f[3] {
                    2
                } else {
                    3
                },
                "{bits}"
            );
            assert_eq!(
                ca_note_confirmation(f[0], f[1], f[2], f[3], f[4]),
                f[0] && f[1] && f[2] && f[3] && f[4],
                "{bits}"
            );
            assert_eq!(ca_snapshot_gate(f[0], f[1]), f[0] && f[1], "{bits}");
            assert_eq!(
                ca_snapshot_row_keep(f[0], f[1], f[2], f[3], f[4]),
                f[0] && f[1] && f[2] && f[3] && f[4],
                "{bits}"
            );
            assert_eq!(
                ca_prompt_event_keep(f[0], f[1], f[2], f[3]),
                f[0] && f[1] && f[2] && f[3],
                "{bits}"
            );
            assert_eq!(ca_failure_apply(f[0], f[1]), f[0] && f[1], "{bits}");
            assert_eq!(
                ca_retryable_fence(f[0], f[1], f[2], f[3]),
                f[0] && f[1] && f[2] && f[3],
                "{bits}"
            );
            assert_eq!(ca_create_room_plumbing(f[0]), f[0], "{bits}");
            assert_eq!(ca_create_reasoning(f[0], f[1]), f[0] && !f[1], "{bits}");
            assert_eq!(
                ca_create_tier_code(f[0], f[1], f[2], f[3]),
                if f[0] && !f[1] {
                    0
                } else if f[2] {
                    1
                } else if f[3] {
                    2
                } else {
                    3
                },
                "{bits}"
            );
            assert_eq!(ca_create_cwd_explicit_drop(f[0]), !f[0], "{bits}");
            assert_eq!(ca_create_source_gui(f[0]), !f[0], "{bits}");
            assert_eq!(
                ca_bot_delivery_route(f[0], f[1]),
                if !f[0] {
                    0
                } else if f[1] {
                    1
                } else {
                    2
                },
                "{bits}"
            );
            assert_eq!(
                ca_bot_stamp(f[0], f[1], f[2]),
                f[0] && f[1] && f[2],
                "{bits}"
            );
        }
        for count in -2..=3i64 {
            assert_eq!(ca_create_unsupported(count), count > 0, "{count}");
        }
        // Count-bearing decisions over revision boundaries,
        // including the strict-greater failure fence.
        for bits in 0..16u32 {
            let f = flags(4, bits);
            for current in [-1i64, 0, 4] {
                for revision in [-2i64, -1, 0, 4, 5] {
                    for event_code in -1..=3i64 {
                        assert_eq!(
                            ca_note_event_route(f[0], f[1], event_code, f[2], f[3], current, revision),
                            if !f[0] || !f[1] {
                                0
                            } else if event_code == 1 {
                                1
                            } else if event_code == 2
                                && f[2]
                                && revision > if f[3] { current } else { -1 }
                            {
                                2
                            } else {
                                3
                            },
                            "{bits} {current} {revision} {event_code}"
                        );
                    }
                    assert_eq!(
                        ca_failure_revision_apply(f[0], f[1], current, revision),
                        f[0] && revision > if f[1] { current } else { -1 },
                        "{bits} {current} {revision}"
                    );
                    assert_eq!(
                        ca_retire_superseded(f[0], f[1], current, revision),
                        f[0] && f[1] && current < revision,
                        "{bits} {current} {revision}"
                    );
                }
            }
        }
    }
}
