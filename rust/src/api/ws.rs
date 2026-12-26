//! Pure helpers from `ws_client.dart`.
use serde_json::{Map, Value};

fn canonical(value: &Value) -> Option<Value> {
    match value {
        Value::Object(map) => {
            let mut keys: Vec<&String> = map.keys().collect();
            // Iterator cmp: same UTF-16 code-unit order, zero allocs
            // (was 2 Vec<u16> collects per comparison).
            keys.sort_by(|a, b| a.encode_utf16().cmp(b.encode_utf16()));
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

// ---- ws2_: ws_client.dart stateful plans (flag/code/count only) ----
macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}
plan!(
    /// Phase 0 server-request respond/fail entry: mask bit0 call inner,
    /// bit1 settle+return true. Phase 1 deliver entry: mask bit0 prompt
    /// respond kind, bit1 preview path, bit2 handlers/listener path.
    ws2_deliver_entry(phase: i64, settled: bool, inner_ok: bool, is_prompt: bool, is_preview: bool) {
        match phase {
            0 => {
                if is_prompt || is_preview { return -1; }
                if inner_ok && settled { return -1; }
                i64::from(!settled) | (i64::from(!settled && inner_ok) << 1)
            }
            1 => {
                if settled || inner_ok { return -1; }
                i64::from(is_prompt) | (i64::from(is_preview) << 1)
                    | (i64::from(!is_preview) << 2)
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 respond answer, 1 fail -32601 (no preview), 2 fail -32603.
    ws2_preview_outcome(threw: bool, has_answer: bool) {
        if has_answer && threw { return -1; }
        if threw { 2 } else if has_answer { 0 } else { 1 }
    }
);
plan!(
    /// 0 handler took it, 1 fail -32601 return false, 2 return true,
    /// 3 fail -32603 return false. Listener flags guarded.
    ws2_deliver_fallback(handler_took: bool, listener_present: bool, listener_took: bool, listener_threw: bool) {
        if (listener_took || listener_threw) && !listener_present { return -1; }
        if listener_took && listener_threw { return -1; }
        if handler_took { 0 }
        else if !listener_present { 1 }
        else if listener_threw { 3 }
        else if listener_took { 2 } else { 1 }
    }
);
plan!(
    /// Canonical answer pick. Approval: 0 deny (empty/non-string
    /// choice), 1 choice. Clarify: 0 empty answer, 1 result answer,
    /// 2 answers[id], 3 first answers value. Guarded flags.
    ws2_canonical_answer(is_approval: bool, choice_ok: bool, has_answer: bool, answers_is_map: bool, answers_has_id: bool, answers_empty: bool) {
        if is_approval {
            if has_answer || answers_is_map || answers_has_id || answers_empty { return -1; }
            return i64::from(choice_ok);
        }
        if choice_ok { return -1; }
        if (answers_has_id || answers_empty) && !answers_is_map { return -1; }
        if answers_has_id && answers_empty { return -1; }
        if has_answer { 1 }
        else if answers_is_map && answers_has_id { 2 }
        else if answers_is_map && !answers_empty { 3 }
        else { 0 }
    }
);
plan!(
    /// Mask bit0 deliver row, bit1 params map present. Guarded flags.
    ws2_open_request_row(is_map: bool, id_is_string: bool, method_is_string: bool, params_is_map: bool) {
        if (id_is_string || method_is_string || params_is_map) && !is_map { return -1; }
        if params_is_map && !(id_is_string && method_is_string) { return -1; }
        let deliver = is_map && id_is_string && method_is_string;
        i64::from(deliver) | (i64::from(deliver && params_is_map) << 1)
    }
);
plan!(
    /// 0 dispatch to listeners, 1 prompt delivered (return), 2 settled
    /// (dispatch + cancel), 3 prompt failed then settled check applies
    /// is folded into 0/2 by the settled flag. Guarded flags.
    ws2_dispatch_event(session_authority: bool, has_listener: bool, prompt_present: bool, deliver_ok: bool, settled_present: bool) {
        if (prompt_present || deliver_ok || settled_present) && !session_authority { return -1; }
        if prompt_present && !has_listener { return -1; }
        if deliver_ok && !prompt_present { return -1; }
        if settled_present && deliver_ok { return -1; }
        if deliver_ok { 1 } else if settled_present { 2 } else { 0 }
    }
);
plan!(
    /// 0 not a prompt event, 1 held already (true, no deliver),
    /// 2 deliver replayed prompt, 3 settled cancel. Guarded flags.
    ws2_replay_prompt(session_authority: bool, has_listener: bool, is_prompt_type: bool, holds_prompt: bool, prompt_present: bool, settled_present: bool) {
        if (holds_prompt || prompt_present || settled_present) && !(session_authority && has_listener) { return -1; }
        if (holds_prompt || prompt_present) && !is_prompt_type { return -1; }
        if settled_present && is_prompt_type { return -1; }
        if prompt_present && holds_prompt { return -1; }
        if !(session_authority && has_listener) { 0 }
        else if is_prompt_type && holds_prompt { 1 }
        else if is_prompt_type && prompt_present { 2 }
        else if !is_prompt_type && settled_present { 3 }
        else { 0 }
    }
);
plan!(
    /// 0 no session listeners, 1 dispatch to session listeners.
    ws2_listeners_gate(session_present: bool, session_empty: bool, listeners_present: bool) {
        if session_empty && !session_present { return -1; }
        if listeners_present && !(session_present && !session_empty) { return -1; }
        i64::from(session_present && !session_empty && listeners_present)
    }
);
plan!(
    /// Mask bit0 proceed with close, bit1 complete ready error,
    /// bit2 notify onConnectionClosed/Changed. Dart increments the
    /// generation itself before any callback, whatever the mask.
    ws2_closed_mask(generation_current: bool, was_connected: bool, ready_incomplete: bool) {
        if (was_connected || ready_incomplete) && !generation_current { return -1; }
        i64::from(generation_current)
            | (i64::from(generation_current && ready_incomplete) << 1)
            | (i64::from(generation_current && was_connected) << 2)
    }
);
plan!(
    /// Mask bit0 note binding, bit1 stored id in ids, bit2 expected id
    /// in ids. Guarded flags.
    ws2_binding_entry(result_is_map: bool, runtime_ok: bool, stored_is_string: bool, expected_is_string: bool) {
        if (runtime_ok || stored_is_string || expected_is_string) && !result_is_map { return -1; }
        if (stored_is_string || expected_is_string) && !runtime_ok { return -1; }
        let note = result_is_map && runtime_ok;
        i64::from(note) | (i64::from(note && stored_is_string) << 1)
            | (i64::from(note && expected_is_string) << 2)
    }
);
plan!(
    /// 0 binding ok, 1 remove stored/expected and return. Guarded
    /// mismatch/type flags in HEAD order; stored gate checked first
    /// by the caller (stored_ok false returns before this plan).
    ws2_binding_mismatch(info_id_mismatch: bool, profile_mismatch: bool, expected_mismatch: bool, profile_bad_type: bool, cwd_bad_type: bool, backend_bad_type: bool) {
        i64::from(info_id_mismatch || profile_mismatch || expected_mismatch
            || profile_bad_type || cwd_bad_type || backend_bad_type)
    }
);
plan!(
    /// 0 keep old binding, 1 replace binding.
    ws2_binding_replace(has_old: bool, runtime_diff: bool, profile_diff: bool, cwd_diff: bool, backend_diff: bool) {
        if (runtime_diff || profile_diff || cwd_diff || backend_diff) && !has_old { return -1; }
        i64::from(!has_old || runtime_diff || profile_diff || cwd_diff || backend_diff)
    }
);
plan!(
    /// One receipt id step: mask bit0 ordered stays, bit1 record
    /// request id. prev -1 (absent) is valid; decline request < 0 or
    /// prev < -1.
    ws2_receipt_step(prev_request: i64, request_id: i64) {
        if request_id < 0 || prev_request < -1 { return -1; }
        if prev_request > request_id { 0 } else { 3 }
    }
);
plan!(
    /// 0 return false (guidance empty / rejected), 1 return true,
    /// 2 throw error, 3 throw invalid ack. Rejected is checked
    /// before the queued shape.
    ws2_steer_ack(guidance_empty: bool, has_error: bool, result_is_map: bool, status_rejected: bool, status_queued: bool, text_matches: bool) {
        if (result_is_map || status_rejected || status_queued || text_matches) && (guidance_empty || has_error) { return -1; }
        if (status_rejected || status_queued || text_matches) && !result_is_map { return -1; }
        if status_rejected && (status_queued || text_matches) { return -1; }
        if guidance_empty { 0 }
        else if has_error { 2 }
        else if status_rejected { 0 }
        else if result_is_map && status_queued && text_matches { 1 }
        else { 3 }
    }
);
plan!(
    /// Mask bit0 include question_id, bit1 lock method, bit2 result
    /// map; codes 4 throw requestId, 5 throw lock needs questionId,
    /// 6 throw error. Guarded flags.
    ws2_clarify_plan(request_empty: bool, has_question_id: bool, lock_answer: bool, has_error: bool, result_is_map: bool) {
        if (has_question_id || lock_answer || has_error || result_is_map) && request_empty { return -1; }
        if (has_error || result_is_map) && lock_answer && !has_question_id { return -1; }
        if result_is_map && has_error { return -1; }
        if request_empty { return 4; }
        if lock_answer && !has_question_id { return 5; }
        if has_error { return 6; }
        i64::from(has_question_id) | (i64::from(lock_answer) << 1)
            | (i64::from(result_is_map) << 2)
    }
);
plan!(
    /// 0 ok, 1 throw requestId, 2 throw error.
    ws2_sensitive_gate(request_empty: bool, has_error: bool) {
        if has_error && request_empty { return -1; }
        if request_empty { 1 } else if has_error { 2 } else { 0 }
    }
);
plan!(
    /// 0 ok, 1 throw error, 2 throw no payload, 3 throw no runtime id.
    /// The runtime id cast stays Dart; flags are is-checks first.
    ws2_resume_gate(has_error: bool, payload_is_map: bool, runtime_present: bool, runtime_empty: bool) {
        if (payload_is_map || runtime_present || runtime_empty) && has_error { return -1; }
        if (runtime_present || runtime_empty) && !payload_is_map { return -1; }
        if runtime_empty && !runtime_present { return -1; }
        if has_error { 1 } else if !payload_is_map { 2 }
        else if !runtime_present || runtime_empty { 3 } else { 0 }
    }
);
plan!(
    /// Mask bit0 include model, bit1 include cwd, bit2 empty history
    /// (message_count int 0 AND messages empty list), bit3 throw.
    ws2_create_mask(has_model: bool, cwd_ok: bool, has_error: bool, payload_is_map: bool, ids_ok: bool, count_is_int_zero: bool, messages_is_list: bool, messages_empty: bool) {
        if (payload_is_map || ids_ok || count_is_int_zero || messages_is_list || messages_empty) && has_error { return -1; }
        if (ids_ok || count_is_int_zero || messages_is_list || messages_empty) && !payload_is_map { return -1; }
        if messages_empty && !messages_is_list { return -1; }
        if (count_is_int_zero || messages_is_list || messages_empty) && !ids_ok { return -1; }
        let empty_history = count_is_int_zero && messages_is_list && messages_empty;
        i64::from(has_model) | (i64::from(cwd_ok) << 1)
            | (i64::from(empty_history) << 2)
            | (i64::from(has_error || !payload_is_map || !ids_ok) << 3)
    }
);
plan!(
    /// 0 ok, 1 throw error, 2 throw not attached, 3 throw no ref.
    /// Mask bit2 atlas map present on ok.
    ws2_attach_gate(has_error: bool, result_ok: bool, ref_empty: bool, atlas_is_map: bool) {
        if (result_ok || ref_empty || atlas_is_map) && has_error { return -1; }
        if (ref_empty || atlas_is_map) && !result_ok { return -1; }
        if atlas_is_map && ref_empty { return -1; }
        if has_error { 1 } else if !result_ok { 2 } else if ref_empty { 3 }
        else { i64::from(atlas_is_map) << 2 }
    }
);
plan!(
    /// 0 ok, 1 throw error, 2 throw confirm required.
    ws2_model_confirm(has_error: bool, payload_is_map: bool, confirm_required: bool) {
        if (payload_is_map || confirm_required) && has_error { return -1; }
        if confirm_required && !payload_is_map { return -1; }
        if has_error { 1 } else if payload_is_map && confirm_required { 2 } else { 0 }
    }
);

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
        // UTF-16 order: U+10000 (surrogate D800) sorts before U+E000,
        // opposite of scalar/UTF-8 order.
        assert_eq!(
            ws_canonical_json(format!("{{\"{}\":1,\"{}\":2}}", '\u{e000}', '\u{10000}'))
                .as_deref(),
            Some(format!("{{\"{}\":2,\"{}\":1}}", '\u{10000}', '\u{e000}').as_str())
        );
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
#[cfg(test)]
mod tests_ws2 {
    use super::*;
    fn b(m: u32, i: u32) -> bool { m >> i & 1 == 1 }
    #[test]
    fn ws2_truth_tables() {
        for m in 0..64u32 {
            let v: Vec<bool> = (0..6).map(|i| b(m, i)).collect();
            assert_eq!(ws2_canonical_answer(v[0], v[1], v[2], v[3], v[4], v[5]),
                if v[0] {
                    if v[2] || v[3] || v[4] || v[5] { -1 } else { i64::from(v[1]) }
                } else if v[1] || ((v[4] || v[5]) && !v[3]) || (v[4] && v[5]) { -1 }
                else if v[2] { 1 } else if v[3] && v[4] { 2 }
                else if v[3] && !v[5] { 3 } else { 0 }, "{m}");
            assert_eq!(ws2_steer_ack(v[0], v[1], v[2], v[3], v[4], v[5]),
                if ((v[2] || v[3] || v[4] || v[5]) && (v[0] || v[1]))
                    || ((v[3] || v[4] || v[5]) && !v[2])
                    || (v[3] && (v[4] || v[5])) { -1 }
                else if v[0] { 0 } else if v[1] { 2 } else if v[3] { 0 }
                else if v[2] && v[4] && v[5] { 1 } else { 3 }, "{m}");
        }
        for m in 0..32u32 {
            let v: Vec<bool> = (0..5).map(|i| b(m, i)).collect();
            assert_eq!(ws2_dispatch_event(v[0], v[1], v[2], v[3], v[4]),
                if ((v[2] || v[3] || v[4]) && !v[0]) || (v[2] && !v[1])
                    || (v[3] && !v[2]) || (v[4] && v[3]) { -1 }
                else if v[3] { 1 } else if v[4] { 2 } else { 0 }, "{m}");
            assert_eq!(ws2_clarify_plan(v[0], v[1], v[2], v[3], v[4]),
                if ((v[1] || v[2] || v[3] || v[4]) && v[0])
                    || ((v[3] || v[4]) && v[2] && !v[1]) || (v[4] && v[3]) { -1 }
                else if v[0] { 4 } else if v[2] && !v[1] { 5 } else if v[3] { 6 }
                else { i64::from(v[1]) | (i64::from(v[2]) << 1) | (i64::from(v[4]) << 2) }, "{m}");
            assert_eq!(ws2_binding_replace(v[0], v[1], v[2], v[3], v[4]),
                if (v[1] || v[2] || v[3] || v[4]) && !v[0] { -1 }
                else { i64::from(!v[0] || v[1] || v[2] || v[3] || v[4]) });
        }
        for m in 0..64u32 {
            let v: Vec<bool> = (0..6).map(|i| b(m, i)).collect();
            assert_eq!(ws2_replay_prompt(v[0], v[1], v[2], v[3], v[4], v[5]),
                if ((v[3] || v[4] || v[5]) && !(v[0] && v[1]))
                    || ((v[3] || v[4]) && !v[2]) || (v[5] && v[2]) || (v[4] && v[3]) { -1 }
                else if !(v[0] && v[1]) { 0 }
                else if v[2] && v[3] { 1 } else if v[2] && v[4] { 2 }
                else if !v[2] && v[5] { 3 } else { 0 }, "{m}");
            assert_eq!(ws2_binding_mismatch(v[0], v[1], v[2], v[3], v[4], v[5]),
                i64::from(v.iter().any(|x| *x)));
        }
        for m in 0..16u32 {
            let v: Vec<bool> = (0..4).map(|i| b(m, i)).collect();
            assert_eq!(ws2_deliver_fallback(v[0], v[1], v[2], v[3]),
                if ((v[2] || v[3]) && !v[1]) || (v[2] && v[3]) { -1 }
                else if v[0] { 0 } else if !v[1] { 1 } else if v[3] { 3 }
                else if v[2] { 2 } else { 1 });
            let deliver = v[0] && v[1] && v[2];
            assert_eq!(ws2_open_request_row(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && !v[0]) || (v[3] && !(v[1] && v[2])) { -1 }
                else { i64::from(deliver) | (i64::from(deliver && v[3]) << 1) });
            assert_eq!(ws2_binding_entry(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && !v[0]) || ((v[2] || v[3]) && !v[1]) { -1 }
                else { let n = v[0] && v[1];
                    i64::from(n) | (i64::from(n && v[2]) << 1) | (i64::from(n && v[3]) << 2) });
            assert_eq!(ws2_resume_gate(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && v[0]) || ((v[2] || v[3]) && !v[1]) || (v[3] && !v[2]) { -1 }
                else if v[0] { 1 } else if !v[1] { 2 } else if !v[2] || v[3] { 3 } else { 0 });
            assert_eq!(ws2_attach_gate(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && v[0]) || ((v[2] || v[3]) && !v[1]) || (v[3] && v[2]) { -1 }
                else if v[0] { 1 } else if !v[1] { 2 } else if v[2] { 3 }
                else { i64::from(v[3]) << 2 });
        }
        for m in 0..8u32 {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            assert_eq!(ws2_listeners_gate(v[0], v[1], v[2]),
                if (v[1] && !v[0]) || (v[2] && !(v[0] && !v[1])) { -1 }
                else { i64::from(v[0] && !v[1] && v[2]) });
            assert_eq!(ws2_closed_mask(v[0], v[1], v[2]),
                if (v[1] || v[2]) && !v[0] { -1 }
                else { i64::from(v[0]) | (i64::from(v[0] && v[2]) << 1) | (i64::from(v[0] && v[1]) << 2) });
            assert_eq!(ws2_model_confirm(v[0], v[1], v[2]),
                if ((v[1] || v[2]) && v[0]) || (v[2] && !v[1]) { -1 }
                else if v[0] { 1 } else if v[1] && v[2] { 2 } else { 0 });
        }
        for m in 0..4u32 {
            let (a, c) = (b(m, 0), b(m, 1));
            assert_eq!(ws2_preview_outcome(a, c), if c && a { -1 } else if a { 2 } else if c { 0 } else { 1 });
            assert_eq!(ws2_sensitive_gate(a, c), if c && a { -1 } else if a { 1 } else if c { 2 } else { 0 });
            assert_eq!(ws2_deliver_entry(0, a, c, false, false),
                if c && a { -1 } else { i64::from(!a) | (i64::from(!a && c) << 1) });
            assert_eq!(ws2_deliver_entry(1, false, false, a, c),
                i64::from(a) | (i64::from(c) << 1) | (i64::from(!c) << 2));
        }
        for prev in -2..4i64 { for req in -1..4i64 {
            assert_eq!(ws2_receipt_step(prev, req),
                if req < 0 || prev < -1 { -1 } else if prev > req { 0 } else { 3 });
        } }
        for m in 0..256u32 {
            let v: Vec<bool> = (0..8).map(|i| b(m, i)).collect();
            let impossible = ((v[3] || v[4] || v[5] || v[6] || v[7]) && v[2])
                || ((v[4] || v[5] || v[6] || v[7]) && !v[3])
                || (v[7] && !v[6])
                || ((v[5] || v[6] || v[7]) && !v[4]);
            let empty = v[5] && v[6] && v[7];
            let exp = if impossible { -1 } else {
                i64::from(v[0]) | (i64::from(v[1]) << 1) | (i64::from(empty) << 2)
                    | (i64::from(v[2] || !v[3] || !v[4]) << 3) };
            assert_eq!(ws2_create_mask(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]), exp, "{m}");
        }
    }
}

