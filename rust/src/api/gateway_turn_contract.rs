//! Pure decisions from `gateway_turn_contract.dart`. Only flags, codes and
//! counts cross the bridge; ids, wire strings and payload text stay in Dart
//! (equality, emptiness, UTF-16 length and regex checks are computed there).

/// Terminal status: completed 3, failed 4, interrupted 5.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_terminal(status: i64) -> bool { (3..=5).contains(&status) }

/// Status from wire equality flags: index, or -1 when none matches.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_status_from_wire(eq0: bool, eq1: bool, eq2: bool, eq3: bool, eq4: bool, eq5: bool) -> i64 {
    if eq0 { 0 } else if eq1 { 1 } else if eq2 { 2 } else if eq3 { 3 } else if eq4 { 4 } else if eq5 { 5 } else { -1 }
}

/// Ready frame gate: 0 ok, 1 not gateway ready.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_ready_gate(method_eq: bool, has_params: bool, type_eq: bool) -> i64 {
    if method_eq && has_params && type_eq { 0 } else { 1 }
}

/// Protocol gate: 0 ok, 1 missing, 2 unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_protocol_gate(has_protocol: bool, name_eq: bool, major: i64) -> i64 {
    if !has_protocol { 1 } else if !name_eq || major != 2 { 2 } else { 0 }
}

/// Capability presence gate: 0 ok, 1 missing capability.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_capability_gate(has_recovery: bool) -> i64 { if has_recovery { 0 } else { 1 } }

/// Session open gate: 0 ok, 1 ready unsupported, 2 missing capability.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_session_open_gate(ready_supported: bool, has_recovery: bool) -> i64 {
    if !ready_supported { 1 } else if !has_recovery { 2 } else { 0 }
}

/// Open capability rejected when unsupported or it adds attachments.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_open_rejected(open_supported: bool, ready_attach: bool, open_attach: bool) -> bool {
    !open_supported || (!ready_attach && open_attach)
}

/// Attachments survive only when both sides support them.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_attachments(ready: bool, open: bool) -> bool { ready && open }

/// Minimum of two supported limits; -1 when either side is missing.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_minimum(has_left: bool, left: i64, has_right: bool, right: i64) -> i64 {
    if !has_left || !has_right { -1 } else if left < right { left } else { right }
}

/// Version gate: 0 ok, 1 missing version, 2 version mismatch shape check.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_version_gate(has_version: bool, version: i64, has_prompt: bool, prompt: i64) -> i64 {
    if !has_version || !has_prompt { 1 } else if version != 2 || prompt != 2 { 2 } else { 0 }
}

/// Mismatched version with a supported shape is a version failure (5).
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_version_shape(shape_supported: bool) -> i64 { if shape_supported { 5 } else { -1 } }

/// Route and id format gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_route_ok(route_eq: bool, mobile_fmt_eq: bool, client_fmt_eq: bool) -> bool {
    route_eq && mobile_fmt_eq && client_fmt_eq
}

/// Shadow flag must be exactly false.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_shadow_ok(is_false: bool) -> bool { is_false }

/// Automatic resubmit must be exactly false.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_resubmit_ok(is_false: bool) -> bool { is_false }

/// Method sets must be present and equal to the expected sets.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_methods_ok(has_methods: bool, has_applies: bool, methods_eq: bool, applies_eq: bool) -> bool {
    has_methods && has_applies && methods_eq && applies_eq
}

/// Retention invalid when missing or turn retention is shorter.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_retention_invalid(has_event: bool, event: i64, has_turn: bool, turn: i64) -> bool {
    !has_event || !has_turn || turn < event
}

/// Core limits invalid when missing or cross-limit order is broken.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_limits_invalid(
    has_event: bool, event: i64, has_turn: bool, has_reserve: bool, reserve: i64,
    has_prompt: bool, has_reconcile_events: bool, has_page: bool, page: i64,
) -> bool {
    !has_event || !has_turn || !has_reserve || reserve > event || !has_prompt
        || !has_reconcile_events || !has_page || page < event
}

/// Attachment limits invalid only when attachments are supported.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_attachment_limits_invalid(
    attach: bool, has_max: bool, has_file: bool, has_image: bool, has_pdf: bool, has_registry: bool,
) -> bool {
    attach && (!has_max || !has_file || !has_image || !has_pdf || !has_registry)
}

/// Binding flags: turn recovery true and automatic resubmit false.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_binding_flags(recovery_true: bool, resubmit_false: bool) -> bool {
    recovery_true && resubmit_false
}

/// Full binding validity from presence and equality flags.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_binding_valid(
    has_runtime: bool, has_stored: bool, has_mobile: bool, has_expected_mobile: bool,
    mobile_eq: bool, has_expected_stored: bool, expected_stored_valid: bool, stored_eq: bool,
    has_version: bool, has_minimum: bool, minimum: i64, version: i64, capability_supported: bool,
) -> bool {
    has_runtime && has_stored && has_mobile && has_expected_mobile && mobile_eq
        && (!has_expected_stored || (expected_stored_valid && stored_eq))
        && has_version
        && (!has_minimum || (minimum > 0 && version >= minimum))
        && capability_supported
}

/// Ack flags: accepted true and automatic resubmit false.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_ack_flags(accepted_true: bool, resubmit_false: bool) -> bool {
    accepted_true && resubmit_false
}

/// Ack validity from presence flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_ack_valid(has_client: bool, has_turn: bool, has_status: bool, has_seq: bool, created_is_bool: bool) -> bool {
    has_client && has_turn && has_status && has_seq && created_is_bool
}

/// Event validity from presence and allowed-type flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_event_valid(
    has_turn: bool, has_message: bool, has_type: bool, type_allowed: bool,
    has_seq: bool, has_payload: bool, payload_valid: bool,
) -> bool {
    has_turn && has_message && has_type && type_allowed && has_seq && has_payload && payload_valid
}

/// Payload validity by type code: 0 start, 1 delta, 2 complete, 3 status.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_payload_valid(type_code: i64, len: i64, text_is_string: bool, has_status: bool, status_terminal: bool) -> bool {
    match type_code {
        0 => len == 0,
        1 => len == 1 && text_is_string,
        2 => len == 2 && text_is_string && has_status && status_terminal,
        3 => len == 1 && has_status,
        _ => false,
    }
}

/// Pending input validity; expiry order is compared in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_pending_valid(
    has_request: bool, has_kind: bool, kind_allowed: bool,
    created_is_num: bool, expires_is_num: bool, expires_after: bool,
) -> bool {
    has_request && has_kind && kind_allowed && created_is_num && expires_is_num && expires_after
}

/// Snapshot validity from presence and terminal flags.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_snapshot_valid(
    has_turn: bool, has_client: bool, has_status: bool, status_terminal: bool,
    has_seq: bool, has_assistant_id: bool, text_is_string: bool, complete_true: bool,
    has_digest: bool, has_final_ref: bool, has_pending_key: bool, pending_valid: bool,
) -> bool {
    has_turn && has_client && has_status && status_terminal && has_seq && has_assistant_id
        && text_is_string && complete_true && has_digest && has_final_ref
        && (!has_pending_key || pending_valid)
}

/// Reconcile pre-gate: cursor non-negative and resubmit disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_reconcile_pre(expected_after: i64, resubmit_false: bool) -> bool {
    expected_after >= 0 && resubmit_false
}

/// Reconcile sequence fields validity.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_reconcile_seq_valid(
    has_earliest: bool, has_last: bool, last: i64, has_next: bool, next: i64,
    has_more_is_bool: bool, expected_after: i64,
) -> bool {
    has_earliest && has_last && has_next && has_more_is_bool
        && last >= expected_after && next <= last
}

/// Snapshot page validity from presence, equality and sequence counts.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_snapshot_page_valid(
    has_snapshot: bool, has_more: bool, snapshot_last: i64, last: i64, next: i64,
    has_expected_turn: bool, turn_eq: bool, has_expected_client: bool, client_eq: bool,
) -> bool {
    has_snapshot && !has_more && snapshot_last == last && next == last
        && (!has_expected_turn || turn_eq)
        && (!has_expected_client || client_eq)
}

/// Events page gate before walking the event list.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_events_gate(
    has_turn: bool, has_status: bool, raw_is_list: bool,
    has_expected_turn: bool, turn_eq: bool, expected_after: i64, earliest: i64,
) -> bool {
    has_turn && has_status && raw_is_list
        && (!has_expected_turn || turn_eq)
        && expected_after >= earliest - 1
}

/// One event in sequence: present, same turn, expected seq.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_event_seq_ok(has_event: bool, turn_eq: bool, seq: i64, expected_seq: i64) -> bool {
    has_event && turn_eq && seq == expected_seq
}

/// Applied cursor: last event seq, or the expected cursor when empty.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_applied_cursor(events_empty: bool, expected_after: i64, last_seq: i64) -> i64 {
    if events_empty { expected_after } else { last_seq }
}

/// Events page final consistency.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_events_final(
    next: i64, applied: i64, has_more: bool, last: i64, events_empty: bool, expected_after: i64,
) -> bool {
    next == applied && has_more == (next < last) && !(events_empty && last > expected_after)
}

/// Strict string set: list of strings without duplicates.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_strict_set_ok(is_list: bool, any_non_string: bool, len: i64, set_len: i64) -> bool {
    is_list && !any_non_string && set_len == len
}

/// Set equality from length and containment flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_set_equals(len_eq: bool, contains_all: bool) -> bool { len_eq && contains_all }

/// Positive int from exact-int presence and value.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_positive(has_exact: bool, value: i64) -> bool { has_exact && value > 0 }

/// Non-negative int from exact-int presence and value.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_non_negative(has_exact: bool, value: i64) -> bool { has_exact && value >= 0 }

/// Required wire string: UTF-16 length and control count come from Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_required_string_ok(
    is_string: bool, empty: bool, trim_eq: bool, utf16_len: i64, control_count: i64,
) -> bool {
    is_string && !empty && trim_eq && utf16_len <= 256 && control_count == 0
}

/// Canonical UUID: regex match and non-zero flags come from Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_uuid_ok(has_candidate: bool, regex_match: bool, is_zero: bool) -> bool {
    has_candidate && regex_match && !is_zero
}

/// Lowercase hex digest: type and regex flags come from Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_digest_ok(is_string: bool, regex_match: bool) -> bool { is_string && regex_match }

/// Deep equality dispatch: 0 identical, 1 both maps, 2 both lists, 3 leaf.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_deep_kind(identical: bool, both_maps: bool, both_lists: bool) -> i64 {
    if identical { 0 } else if both_maps { 1 } else if both_lists { 2 } else { 3 }
}

/// Deep map equality needs equal lengths first.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc_deep_map_len_ok(left_len: i64, right_len: i64) -> bool { left_len == right_len }

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes() {
        assert_eq!(gtc_status_from_wire(false, false, false, true, false, false), 3);
        assert_eq!(gtc_status_from_wire(false, false, false, false, false, false), -1);
        assert_eq!(gtc_ready_gate(true, true, true), 0);
        assert_eq!(gtc_ready_gate(true, false, true), 1);
        assert_eq!(gtc_protocol_gate(false, true, 2), 1);
        assert_eq!(gtc_protocol_gate(true, true, 1), 2);
        assert_eq!(gtc_protocol_gate(true, true, 2), 0);
        assert_eq!(gtc_session_open_gate(false, true), 1);
        assert_eq!(gtc_session_open_gate(true, false), 2);
        assert_eq!(gtc_minimum(true, 5, true, 3), 3);
        assert_eq!(gtc_minimum(false, 5, true, 3), -1);
        assert_eq!(gtc_version_gate(true, 3, true, 2), 2);
        assert_eq!(gtc_version_shape(true), 5);
        assert_eq!(gtc_version_shape(false), -1);
        assert_eq!(gtc_applied_cursor(true, 7, 9), 7);
        assert_eq!(gtc_applied_cursor(false, 7, 9), 9);
        assert_eq!(gtc_deep_kind(false, true, false), 1);
        assert_eq!(gtc_deep_kind(false, false, false), 3);
    }

    #[test]
    fn gates() {
        assert!(gtc_terminal(3) && gtc_terminal(5) && !gtc_terminal(2));
        assert!(gtc_open_rejected(true, false, true));
        assert!(!gtc_open_rejected(true, true, true));
        assert!(gtc_retention_invalid(true, 10, true, 9));
        assert!(!gtc_retention_invalid(true, 10, true, 10));
        assert!(gtc_limits_invalid(true, 10, true, true, 11, true, true, true, 10));
        assert!(gtc_limits_invalid(true, 10, true, true, 5, true, true, true, 9));
        assert!(!gtc_limits_invalid(true, 10, true, true, 5, true, true, true, 10));
        assert!(gtc_attachment_limits_invalid(true, true, true, false, true, true));
        assert!(!gtc_attachment_limits_invalid(false, false, false, false, false, false));
        assert!(gtc_payload_valid(2, 2, true, true, true));
        assert!(!gtc_payload_valid(2, 2, true, true, false));
        assert!(!gtc_payload_valid(9, 0, false, false, false));
        assert!(gtc_required_string_ok(true, false, true, 256, 0));
        assert!(!gtc_required_string_ok(true, false, true, 257, 0));
        assert!(!gtc_required_string_ok(true, false, true, 3, 1));
        assert!(gtc_events_final(5, 5, true, 9, false, 0));
        assert!(!gtc_events_final(0, 0, false, 9, true, 0));
        assert!(gtc_binding_valid(true, true, true, true, true, false, false, false, true, true, 2, 2, true));
        assert!(!gtc_binding_valid(true, true, true, true, true, false, false, false, true, true, 0, 2, true));
    }
}
