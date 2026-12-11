//! Pure helpers from `ws_client.dart`.
use serde_json::{Map, Value};

fn canonical(value: &Value) -> Option<Value> {
    match value {
        Value::Object(map) => {
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort_by(|a, b| {
                a.encode_utf16()
                    .collect::<Vec<u16>>()
                    .cmp(&b.encode_utf16().collect::<Vec<u16>>())
            });
            let mut out = Map::new();
            for key in keys {
                out.insert(key.clone(), canonical(&map[key])?);
            }
            Some(Value::Object(out))
        }
        Value::Array(items) => Some(Value::Array(
            items.iter().map(canonical).collect::<Option<Vec<_>>>()?,
        )),
        Value::Number(n) => {
            // Dart jsonEncode double formatting only claimed for integers and
            // integer-valued doubles below 1e15; else Dart fallback.
            let safe = n.is_i64()
                || n.is_u64()
                || n.as_f64()
                    .is_some_and(|f| f.is_finite() && f.fract() == 0.0 && f.abs() < 1e15);
            if safe {
                Some(value.clone())
            } else {
                None
            }
        }
        _ => Some(value.clone()),
    }
}

/// Dart `_canonicalJson`: recursively key-sorted JSON encoding.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_canonical_json(value_json: String) -> Option<String> {
    let value: Value = serde_json::from_str(&value_json).ok()?;
    serde_json::to_string(&canonical(&value)?).ok()
}

/// Dart `isRejectedSubmissionIdError` on code + message.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_rejected_submission_id(code: Option<i32>, message: String) -> bool {
    if code == Some(4094) {
        return true;
    }
    if !matches!(code, Some(4000) | Some(-32602)) {
        return false;
    }
    let lower = message.to_lowercase();
    lower.contains("submission_id")
        && ["extra", "not permitted", "unexpected", "unknown"]
            .iter()
            .any(|needle| lower.contains(needle))
}

/// Connect gate: 0 proceed, 1 already connected, 2 in progress.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_connect_gate(connected: bool, has_channel: bool) -> i32 {
    if connected {
        1
    } else if has_channel {
        2
    } else {
        0
    }
}

/// Ticket travels in the subprotocol only when present after Dart trim.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_use_ticket_protocol(ticket_in_subprotocol: bool, ticket_nonempty: bool) -> bool {
    ticket_in_subprotocol && ticket_nonempty
}

/// Heartbeat plan: 0 disabled, 1 skip tick, 2 timeout-close, 3 ping.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_heartbeat_plan(
    interval_ms: i64,
    deadline_ms: i64,
    generation_current: bool,
    connected: bool,
    silence_ms: i64,
) -> i32 {
    if interval_ms <= 0 || deadline_ms <= 0 {
        0
    } else if !generation_current || !connected {
        1
    } else if silence_ms >= deadline_ms {
        2
    } else {
        3
    }
}

/// Close proceeds when connected or a channel exists.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_close_gate(connected: bool, has_channel: bool) -> bool {
    connected || has_channel
}

/// Inbound route: 0 ignore, 1 server request, 2 gateway ready, 3 event,
/// 4 response. Id kind: 0 null, 1 string, 2 other non-null.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn ws_inbound_route(
    id_kind: i32,
    method_is_event: bool,
    method_present: bool,
    params_is_map: bool,
    params_type_is_gateway_ready: bool,
    has_pending: bool,
) -> i32 {
    if id_kind == 1 && method_present && !method_is_event {
        1
    } else if method_is_event && id_kind == 0 && params_is_map {
        if params_type_is_gateway_ready {
            2
        } else {
            3
        }
    } else if id_kind != 0 && has_pending {
        4
    } else {
        0
    }
}

/// Response plan bitmask: 1 remove stream, 2 dispatch stream event.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_response_plan(method_is_null: bool, params_is_null: bool) -> i32 {
    if method_is_null || params_is_null {
        1
    } else {
        2
    }
}

/// Ready frame session authority flag, exactly true.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_ready_authority(
    frame_present: bool,
    params_is_map: bool,
    payload_is_map: bool,
    flag_is_true: bool,
) -> bool {
    frame_present && params_is_map && payload_is_map && flag_is_true
}

/// Ready pin: 0 ignore stale, 1 pin, 2 duplicate, 3 drift.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_ready_pin(generation_current: bool, pinned_is_null: bool, canonical_equal: bool) -> i32 {
    if !generation_current {
        0
    } else if pinned_is_null {
        1
    } else if canonical_equal {
        2
    } else {
        3
    }
}

/// Advertise server-request support once, only with a handler.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_advertise_gate(
    already_advertised: bool,
    has_listener: bool,
    handlers_empty: bool,
) -> bool {
    !already_advertised && (has_listener || !handlers_empty)
}

/// Capability reply bitmask: 1 activity accepted, 2 declare toolsets.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_capability_reply(
    generation_current: bool,
    activity_is_true: bool,
    toolsets_is_true: bool,
) -> i32 {
    if !generation_current {
        0
    } else {
        i32::from(activity_is_true) | (i32::from(toolsets_is_true) << 1)
    }
}

/// Declare client toolsets when asked and generation still current.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_declare_gate(declare: bool, generation_current: bool) -> bool {
    declare && generation_current
}

/// Send gate: connected with a channel.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_send_gate(connected: bool, has_channel: bool) -> bool {
    connected && has_channel
}

/// Credential pick: 0 none, 1 ticket, 2 token. Presence after Dart trim.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_credential_pick(ticket_nonempty: bool, token_nonempty: bool) -> i32 {
    if ticket_nonempty {
        1
    } else if token_nonempty {
        2
    } else {
        0
    }
}

/// Add profile param when named and not already set by the caller.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_with_profile(profile_nonempty: bool, params_has_profile: bool) -> bool {
    profile_nonempty && !params_has_profile
}

/// Queue-change notify for a session.info pending list.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_queue_notify(type_is_session_info: bool, pending_is_list: bool) -> bool {
    type_is_session_info && pending_is_list
}

/// Adopt a confirmed cwd only into an existing, different binding.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_adopt_cwd(has_old: bool, cwd_equal: bool) -> bool {
    has_old && !cwd_equal
}

/// Record an execution generation when it advances the known one.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_generation_step(
    session_nonempty: bool,
    value_is_int: bool,
    known: Option<i64>,
    value: i64,
) -> bool {
    session_nonempty && value_is_int && known.is_none_or(|known| value > known)
}

/// Control generation: 0 null on legacy, 1 throw unknown, 2 value.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_control_generation(session_authority: bool, generation_present: bool) -> i32 {
    if !session_authority {
        0
    } else if !generation_present {
        1
    } else {
        2
    }
}

/// Reasoning effort pick: index into the Dart list, or -1 for the default.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_reasoning_pick(code: i32) -> i32 {
    if (0..8).contains(&code) {
        code
    } else {
        -1
    }
}

/// Model value shape: 0 session only, 1 with provider flag.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_model_value_shape(provider_empty: bool, provider_is_custom: bool) -> i32 {
    if provider_empty || provider_is_custom {
        0
    } else {
        1
    }
}


/// Envelope id validity (session/turn/message): 1 valid, 0 invalid,
/// -1 decline. Length is Dart UTF-16 code units; trim equality and
/// the control scan stay in Dart so Unicode trim semantics hold.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_envelope_id_code(
    is_string: bool,
    length: i64,
    trim_equal: bool,
    has_control: bool,
) -> i64 {
    if length < 0 || (!is_string && (length != 0 || trim_equal || has_control)) {
        return -1;
    }
    i64::from(is_string && length > 0 && length <= 256 && trim_equal && !has_control)
}

/// Prompt-submit admission plan: 0 proceed, 1 connection closed,
/// 2 admission revoked, -1 decline. May-send is -1 false, 0 null,
/// 1 true; the before-send await stays in Dart before each call.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_submit_admission_code(connected: bool, channel_same: bool, may_send_code: i64) -> i64 {
    if !(-1..=1).contains(&may_send_code) {
        return -1;
    }
    if !connected || !channel_same {
        1
    } else if may_send_code == -1 {
        2
    } else {
        0
    }
}

/// Prompt-submit receipt mask: bit0 call onAccepted, bit1 return
/// early (voice stopped only), -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_submit_receipt_mask(
    result_is_map: bool,
    voice_stopped: bool,
    accepted_status: bool,
) -> i64 {
    if !result_is_map && (voice_stopped || accepted_status) {
        return -1;
    }
    let mut mask = 0;
    if result_is_map && (voice_stopped || accepted_status) { mask |= 1; }
    if result_is_map && voice_stopped { mask |= 2; }
    mask
}

/// Prompt-submit retry branch: 1 retry without the rejected
/// deep-truncate field (submission id and onSent kept), 2 legacy
/// retry without submission_id (admission revalidated by Dart),
/// 0 throw the original error. Both flags true is impossible from
/// a guarded caller and declines.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_submit_retry_code(deep_rejected: bool, submission_rejected: bool) -> i64 {
    match (deep_rejected, submission_rejected) {
        (true, false) => 1,
        (false, true) => 2,
        (false, false) => 0,
        (true, true) => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ws_helpers_match_dart() {
        assert_eq!(
            ws_canonical_json(r#"{"b":{"d":1,"c":2},"a":[3]}"#.into()).as_deref(),
            Some(r#"{"a":[3],"b":{"c":2,"d":1}}"#)
        );
        assert_eq!(ws_canonical_json(r#"{"x":0.1}"#.into()), None);
        assert!(ws_rejected_submission_id(Some(4094), "x".into()));
        assert!(ws_rejected_submission_id(
            Some(4000),
            "Extra inputs are not permitted: submission_id".into()
        ));
        assert!(!ws_rejected_submission_id(
            Some(4001),
            "submission_id extra".into()
        ));
    }

    #[test]
    fn ws_decisions_match_dart() {
        assert_eq!(ws_connect_gate(true, true), 1);
        assert_eq!(ws_connect_gate(false, true), 2);
        assert_eq!(ws_connect_gate(false, false), 0);
        assert!(ws_use_ticket_protocol(true, true));
        assert_eq!(ws_heartbeat_plan(0, 45, true, true, 0), 0);
        assert_eq!(ws_heartbeat_plan(10, 45, false, true, 99), 1);
        assert_eq!(ws_heartbeat_plan(10, 45, true, true, 45), 2);
        assert_eq!(ws_heartbeat_plan(10, 45, true, true, -5), 3);
        assert!(!ws_close_gate(false, false));
        assert_eq!(ws_inbound_route(1, false, true, false, false, false), 1);
        assert_eq!(ws_inbound_route(0, true, true, true, true, false), 2);
        assert_eq!(ws_inbound_route(0, true, true, true, false, false), 3);
        assert_eq!(ws_inbound_route(2, false, false, false, false, true), 4);
        assert_eq!(ws_inbound_route(2, false, false, false, false, false), 0);
        assert_eq!(ws_response_plan(true, false), 1);
        assert_eq!(ws_response_plan(false, false), 2);
        assert!(ws_ready_authority(true, true, true, true));
        assert_eq!(ws_ready_pin(true, true, false), 1);
        assert_eq!(ws_ready_pin(true, false, true), 2);
        assert_eq!(ws_ready_pin(true, false, false), 3);
        assert!(ws_advertise_gate(false, false, false));
        assert!(!ws_advertise_gate(false, false, true));
        assert_eq!(ws_capability_reply(true, true, true), 3);
        assert_eq!(ws_capability_reply(false, true, true), 0);
        assert!(ws_declare_gate(true, true));
        assert!(ws_send_gate(true, true));
        assert_eq!(ws_credential_pick(false, true), 2);
        assert!(ws_with_profile(true, false));
        assert!(ws_queue_notify(true, true));
        assert!(ws_adopt_cwd(true, false));
        assert!(ws_generation_step(true, true, Some(2), 3));
        assert!(!ws_generation_step(true, true, Some(3), 3));
        assert_eq!(ws_control_generation(true, false), 1);
        assert_eq!(ws_reasoning_pick(8), -1);
        assert_eq!(ws_model_value_shape(false, true), 0);
    }

    #[test]
    fn submit_plans() {
        assert_eq!(ws_envelope_id_code(true, 3, true, false), 1);
        assert_eq!(ws_envelope_id_code(true, 0, true, false), 0);
        assert_eq!(ws_envelope_id_code(true, 257, true, false), 0);
        assert_eq!(ws_envelope_id_code(true, 3, false, false), 0);
        assert_eq!(ws_envelope_id_code(true, 3, true, true), 0);
        assert_eq!(ws_envelope_id_code(false, 0, false, false), 0);
        assert_eq!(ws_envelope_id_code(false, 3, false, false), -1);
        assert_eq!(ws_submit_admission_code(true, true, 0), 0);
        assert_eq!(ws_submit_admission_code(false, true, 1), 1);
        assert_eq!(ws_submit_admission_code(true, false, 1), 1);
        assert_eq!(ws_submit_admission_code(true, true, -1), 2);
        assert_eq!(ws_submit_admission_code(true, true, 2), -1);
        assert_eq!(ws_submit_receipt_mask(true, true, false), 3);
        assert_eq!(ws_submit_receipt_mask(true, false, true), 1);
        assert_eq!(ws_submit_receipt_mask(true, false, false), 0);
        assert_eq!(ws_submit_receipt_mask(false, true, false), -1);
        assert_eq!(ws_submit_retry_code(true, false), 1);
        assert_eq!(ws_submit_retry_code(false, true), 2);
        assert_eq!(ws_submit_retry_code(false, false), 0);
        assert_eq!(ws_submit_retry_code(true, true), -1);
    }
}
