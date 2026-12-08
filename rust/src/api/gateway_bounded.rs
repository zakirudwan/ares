//! Bounded-apply decisions from
//! `lib/core/services/gateway_turn_coordinator.dart`
//! (`_applyBoundedEvent`, `_applyBoundedReconcilePage`,
//! `_stateBytesWithinCapability`), ported as pure functions.
//!
//! The reducer itself (`GatewayTurnRecoveryState.applyEvent` /
//! `applyReconcilePage`), journal entry construction (`_entryFromState`),
//! persistence, and observers stay Dart; only the capability arithmetic
//! that decides fail-closed vs accept moves here. Dart keeps the original
//! arithmetic as fallback when the native library is unavailable.

/// Dart `_stateBytesWithinCapability`: the retained event payload bytes fit
/// the turn budget, holding back the terminal-event reserve until a
/// terminal event is recorded.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_state_bytes_within_capability(
    event_payload_bytes: i32,
    terminal_event_recorded: bool,
    max_turn_bytes: i32,
    terminal_event_reserve_bytes: i32,
) -> bool {
    let allowed = if terminal_event_recorded {
        max_turn_bytes
    } else {
        max_turn_bytes - terminal_event_reserve_bytes
    };
    allowed >= 0 && event_payload_bytes <= allowed
}

/// Dart `_applyBoundedEvent` decision, after Dart has tentatively applied
/// the (pure, immutable) event: `0` = fail closed with
/// `protocolViolation` on the pre-apply state, `1` = return the applied
/// state. An oversized single event fails before acceptance is considered;
/// a duplicate/gap/terminal-rejected event (`seq != last_seq + 1`) or an
/// already fail-closed result is returned as applied; a newly accepted
/// event must keep total payload bytes within the (reserve-adjusted) turn
/// budget.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_bounded_event_outcome(
    payload_bytes: i32,
    seq: i32,
    last_seq: i32,
    next_event_payload_bytes: i32,
    next_terminal_event_recorded: bool,
    next_fail_closed: bool,
    max_event_bytes: i32,
    max_turn_bytes: i32,
    terminal_event_reserve_bytes: i32,
) -> i32 {
    if payload_bytes > max_event_bytes {
        return 0;
    }
    let newly_accepted = seq == last_seq + 1;
    if !newly_accepted || next_fail_closed {
        return 1;
    }
    if gateway_state_bytes_within_capability(
        next_event_payload_bytes,
        next_terminal_event_recorded,
        max_turn_bytes,
        terminal_event_reserve_bytes,
    ) {
        1
    } else {
        0
    }
}

/// Dart `_applyBoundedReconcilePage` snapshot guard: a snapshot page is
/// applied only when the snapshot exists and its assistant text fits the
/// whole turn budget (UTF-8 bytes). `None` is a missing snapshot.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_bounded_snapshot_ok(assistant_text: Option<String>, max_turn_bytes: i32) -> bool {
    match assistant_text {
        Some(text) => (text.len() as i32) <= max_turn_bytes,
        None => false,
    }
}


fn uuid_shape(value: &str, version: fn(u8) -> bool) -> bool {
    if value.len() != 36 { return false; }
    let b = value.as_bytes();
    let hex = |i: usize| b[i].is_ascii_digit() || (b'a'..=b'f').contains(&b[i]);
    [8,13,18,23].iter().all(|&i| b[i]==b'-')
        && (0..36).filter(|i| ![8,13,18,23].contains(i)).all(hex)
        && version(b[14]) && matches!(b[19], b'8'|b'9'|b'a'|b'b')
}

/// Dart `_canonicalV4Uuid`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_canonical_v4_uuid(value: String) -> bool {
    uuid_shape(&value, |v| v == b'4')
}

/// Dart `_canonicalPersistedUuid`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_canonical_persisted_uuid(value: String) -> bool {
    value != "00000000-0000-0000-0000-000000000000"
        && uuid_shape(&value, |v| (b'1'..=b'8').contains(&v))
}

/// Dart `_ambiguousJsonRpcFailure` on message + reason.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_ambiguous_failure(message: String, reason: Option<String>) -> bool {
    message == "Timeout"
        || matches!(
            reason.as_deref(),
            Some("connection_closed"|"transport_closed"|"transport_error"|"websocket_error"|"socket_error")
        )
}

/// Dart `_coordinatorCapabilitySupported`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_capability_supported(
    supported: bool,
    max_turn_bytes: Option<i32>,
    terminal_reserve_bytes: Option<i32>,
) -> bool {
    supported
        && matches!((max_turn_bytes, terminal_reserve_bytes), (Some(m), Some(r)) if r <= m)
}

/// Dart coordinator `_boundedIdentity` (also rejects 127..=159).
/// None = non-ASCII edge, Dart trim decides.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_bounded_identity(value: String) -> Option<bool> {
    let first = value.chars().next();
    let last = value.chars().next_back();
    if first.is_some_and(|c| !c.is_ascii()) || last.is_some_and(|c| !c.is_ascii()) {
        return None;
    }
    Some(
        !value.is_empty()
            && value.encode_utf16().count() <= 256
            && value.trim_matches(|c: char| c.is_ascii_whitespace()) == value
            && !value.encode_utf16().any(|u| u < 32 || (127..=159).contains(&u)),
    )
}

/// Dart coordinator `_lowerHexDigest`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_lower_hex_digest(value: String) -> bool {
    value.len() == 64
        && value.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// Dart `_validMediaType`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_valid_media_type(value: String) -> Option<bool> {
    let first = value.chars().next();
    let last = value.chars().next_back();
    if first.is_some_and(|c| !c.is_ascii()) || last.is_some_and(|c| !c.is_ascii()) {
        return None;
    }
    let token = |t: &str| {
        !t.is_empty()
            && t.bytes().all(|b| {
                b.is_ascii_lowercase() || b.is_ascii_digit()
                    || matches!(b, b'!'|b'#'|b'$'|b'&'|b'^'|b'_'|b'.'|b'+'|b'-')
            })
    };
    let parts: Vec<&str> = value.split('/').collect();
    Some(
        !value.is_empty()
            && value.encode_utf16().count() <= 256
            && value.trim_matches(|c: char| c.is_ascii_whitespace()) == value
            && parts.len() == 2
            && token(parts[0])
            && token(parts[1]),
    )
}

fn ready_payload(frame_json: &str) -> Option<serde_json::Map<String, serde_json::Value>> {
    let frame: serde_json::Value = serde_json::from_str(frame_json).ok()?;
    let params = frame.get("params")?.as_object()?;
    if params.get("type").and_then(|t| t.as_str()) != Some("gateway.ready") {
        return None;
    }
    params.get("payload")?.as_object().cloned()
}

/// Dart `_readyFailureAllowsLegacy` on failure name + frame JSON.
/// None = frame does not parse as JSON object shape Dart would read.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_ready_failure_allows_legacy(failure: String, frame_json: String) -> bool {
    let Some(payload) = ready_payload(&frame_json) else { return false };
    let protocol = payload.get("protocol").and_then(|p| p.as_object());
    match failure.as_str() {
        "missingProtocol" => !payload.contains_key("protocol"),
        "unsupportedProtocol" => protocol.is_some_and(|p| {
            p.get("name").is_some_and(|n| n.is_string())
                && p.get("major").and_then(|m| m.as_i64()).is_some()
        }),
        "missingCapability" => {
            if protocol.is_none() { return false; }
            if !payload.contains_key("capabilities") { return true; }
            payload.get("capabilities").and_then(|c| c.as_object())
                .is_some_and(|c| !c.contains_key("turn_recovery"))
        }
        "unsupportedCapabilityVersion" => {
            protocol.is_some()
                && payload.get("capabilities").and_then(|c| c.as_object())
                    .is_some_and(|c| c.get("turn_recovery").is_some_and(|t| t.is_object()))
        }
        _ => false,
    }
}

/// Dart `_readyLacksRecoveryContractCleanly`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_ready_lacks_recovery_cleanly(failure: String, frame_json: String) -> bool {
    if !matches!(failure.as_str(), "missingProtocol" | "missingCapability") {
        return false;
    }
    let Some(payload) = ready_payload(&frame_json) else { return false };
    if !payload.contains_key("protocol") {
        return true;
    }
    payload.get("capabilities").and_then(|c| c.as_object())
        .is_some_and(|c| !c.contains_key("turn_recovery"))
}


/// Dart `_settleIfDone` decision (TurnCore slice): a fail-closed turn
/// settles, and so does a terminal turn with no required action.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_settle_decision(
    is_fail_closed: bool,
    is_terminal: bool,
    required_action_none: bool,
) -> bool {
    is_fail_closed || (is_terminal && required_action_none)
}

/// Dart `_settleState` tombstone eviction plan: the oldest keys to drop so
/// at most max_tombstones remain, in insertion order.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_tombstone_evict_plan(keys_json: String, max_tombstones: i32) -> Option<String> {
    let keys: serde_json::Value = serde_json::from_str(&keys_json).ok()?;
    let keys = keys.as_array()?;
    let excess = keys.len().saturating_sub(max_tombstones.max(0) as usize);
    let out: Vec<serde_json::Value> = keys.iter().take(excess).cloned().collect();
    Some(serde_json::Value::Array(out).to_string())
}

/// Dart `_clientTurnIdForTurnId` lookup plan: active mapping first, then
/// settled tombstones in insertion order. Empty string means no match;
/// a non-string raw turn id never matches.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_client_turn_lookup_plan(
    active_json: String,
    tombstones_json: String,
    raw_turn_id_json: String,
) -> Option<String> {
    let raw: serde_json::Value = serde_json::from_str(&raw_turn_id_json).ok()?;
    let Some(raw) = raw.as_str() else {
        return Some(String::new());
    };
    let active: serde_json::Value = serde_json::from_str(&active_json).ok()?;
    if let Some(found) = active.get(raw).and_then(|v| v.as_str()) {
        return Some(found.to_string());
    }
    let tombstones: serde_json::Value = serde_json::from_str(&tombstones_json).ok()?;
    for row in tombstones.as_array()? {
        if row.get("turn_id").and_then(|v| v.as_str()) == Some(raw) {
            return Some(row.get("key")?.as_str()?.to_string());
        }
    }
    Some(String::new())
}

/// Dart `_attachmentReceiptFromWire` validation plan: the receipt fields
/// as JSON, or the string invalid. Non-ASCII identity/media edges return
/// None so Dart validators decide.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_attachment_receipt_plan(
    result_json: String,
    expected_byte_length: i32,
) -> Option<String> {
    let result: serde_json::Value = serde_json::from_str(&result_json).ok()?;
    let result = result.as_object()?;
    let invalid = || Some("invalid".to_string());
    if result.get("attached") != Some(&serde_json::Value::Bool(true))
        || ["path", "ref_path", "ref_text"]
            .iter()
            .any(|k| result.contains_key(*k))
    {
        return invalid();
    }
    let attachment_id = result.get("attachment_id").and_then(|v| v.as_str());
    let digest = result.get("sha256").and_then(|v| v.as_str());
    let byte_length = result.get("byte_length").and_then(|v| v.as_i64());
    let media_type = result.get("media_type").and_then(|v| v.as_str());
    let (Some(attachment_id), Some(digest), Some(byte_length), Some(media_type)) =
        (attachment_id, digest, byte_length, media_type)
    else {
        return invalid();
    };
    match gateway_bounded_identity(attachment_id.to_string()) {
        Some(true) => {}
        Some(false) => return invalid(),
        None => return None,
    }
    match gateway_valid_media_type(media_type.to_string()) {
        Some(true) => {}
        Some(false) => return invalid(),
        None => return None,
    }
    if !gateway_lower_hex_digest(digest.to_string())
        || byte_length != i64::from(expected_byte_length)
    {
        return invalid();
    }
    let mut out = serde_json::Map::new();
    out.insert("attachment_id".into(), attachment_id.into());
    out.insert("sha256".into(), digest.into());
    out.insert("byte_length".into(), byte_length.into());
    out.insert("media_type".into(), media_type.into());
    Some(serde_json::Value::Object(out).to_string())
}

/// Dart `_validatedAttachments` decision plan. Input JSON: rows (id, kind,
/// byte_length, staged_identical, generation), transport_generation,
/// supported, and the capability limits (null where Dart would deref and
/// throw, which returns None so Dart throws the original). Output code:
/// 0 ok, 1 unsupported capability, 2 invalid response, 3 aggregate limit.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_validated_attachments_plan(input_json: String) -> Option<i32> {
    let input: serde_json::Value = serde_json::from_str(&input_json).ok()?;
    let rows = input.get("rows")?.as_array()?;
    if rows.is_empty() {
        return Some(0);
    }
    let supported = input.get("supported")?.as_bool()?;
    if !supported {
        return Some(1);
    }
    let max_attachments = input.get("max_attachments")?.as_i64()?;
    if rows.len() as i64 > max_attachments {
        return Some(1);
    }
    let generation = input.get("transport_generation")?.as_i64()?;
    let mut seen: Vec<&str> = Vec::new();
    let mut total: i64 = 0;
    for row in rows {
        let limit = if row.get("kind").and_then(|v| v.as_str()) == Some("image") {
            input.get("max_image_bytes")?.as_i64()?
        } else {
            input.get("max_file_bytes")?.as_i64()?
        };
        let id = row.get("id")?.as_str()?;
        let byte_length = row.get("byte_length")?.as_i64()?;
        if row.get("staged_identical").and_then(|v| v.as_bool()) != Some(true)
            || row.get("generation").and_then(|v| v.as_i64()) != Some(generation)
            || seen.contains(&id)
            || byte_length > limit
        {
            return Some(2);
        }
        seen.push(id);
        total += byte_length;
    }
    let registry = input.get("max_registry_bytes")?.as_i64()?;
    Some(if total > registry { 3 } else { 0 })
}

/// Dart interrupt result validation (TurnCore recovery slice): automatic
/// resubmit off, ids match, status is a known recovery status, last_seq is
/// an int not behind the known cursor. None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_interrupt_result_ok(
    result_json: String,
    client_turn_id: String,
    turn_id: Option<String>,
    last_seq: i32,
) -> Option<bool> {
    let result: serde_json::Value = serde_json::from_str(&result_json).ok()?;
    let status_ok = matches!(
        result.get("status").and_then(|v| v.as_str()),
        Some("accepted"|"running"|"waiting_input"|"completed"|"failed"|"interrupted")
    );
    let seq = result.get("last_seq").and_then(|v| v.as_i64());
    Some(
        result.get("automatic_resubmit").and_then(|v| v.as_bool()) == Some(false)
            && result.get("client_turn_id").and_then(|v| v.as_str()) == Some(client_turn_id.as_str())
            && turn_id.as_deref().is_none_or(|t| result.get("turn_id").and_then(|v| v.as_str()) == Some(t))
            && status_ok
            && seq.is_some_and(|v| v >= i64::from(last_seq)),
    )
}

fn recovery_status_terminal(status: &str) -> Option<bool> {
    match status {
        "accepted" | "running" | "waiting_input" => Some(false),
        "completed" | "failed" | "interrupted" => Some(true),
        _ => None,
    }
}

/// Dart `_transitionAllowed` for recovery statuses. None = unknown status,
/// Dart fallback keeps the original semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_recovery_transition_allowed(from: String, to: String) -> Option<bool> {
    let from_terminal = recovery_status_terminal(&from)?;
    recovery_status_terminal(&to)?;
    if from == to {
        return Some(true);
    }
    if from_terminal {
        return Some(false);
    }
    Some(match from.as_str() {
        "accepted" => matches!(to.as_str(), "running" | "failed" | "interrupted"),
        "running" => matches!(
            to.as_str(),
            "waiting_input" | "completed" | "failed" | "interrupted"
        ),
        "waiting_input" => matches!(to.as_str(), "running" | "failed" | "interrupted"),
        _ => false,
    })
}

/// Dart `applyAck` decision plan. Codes: 0 keep, 1 fail client mismatch,
/// 2 fail turn mismatch, 3 fail protocol, 4 ahead-reconcile, 5 fail invalid
/// transition, 6 apply, 7 apply completed-without-material. None = fallback.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_recovery_ack_plan(
    has_failure: bool,
    client_matches: bool,
    turn_matches: bool,
    ack_last_seq: i32,
    last_seq: i32,
    status: Option<String>,
    ack_status: String,
    has_terminal_result: bool,
) -> Option<i32> {
    recovery_status_terminal(&ack_status)?;
    if let Some(s) = &status {
        recovery_status_terminal(s)?;
    }
    if has_failure {
        return Some(0);
    }
    if !client_matches {
        return Some(1);
    }
    if !turn_matches {
        return Some(2);
    }
    if ack_last_seq < last_seq {
        return Some(3);
    }
    if ack_last_seq > last_seq {
        return Some(4);
    }
    if let Some(s) = &status {
        if gateway_recovery_transition_allowed(s.clone(), ack_status.clone()) != Some(true) {
            return Some(5);
        }
    }
    Some(if ack_status == "completed" && !has_terminal_result {
        7
    } else {
        6
    })
}

/// Dart `applyEvent` pre-accept decision plan. duplicate: 0 none, 1 same,
/// 2 conflict. Codes: 0 keep, 1 fail turn mismatch, 2 fail duplicate
/// conflict, 3 fail invalid transition, 4 gap-reconcile, 5 fail protocol,
/// 6 accept.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_recovery_event_plan(
    has_failure: bool,
    turn_matches: bool,
    duplicate: i32,
    is_terminal: bool,
    seq: i32,
    last_seq: i32,
    payload_negative: bool,
) -> i32 {
    if has_failure {
        return 0;
    }
    if !turn_matches {
        return 1;
    }
    match duplicate {
        1 => return 0,
        2 => return 2,
        _ => {}
    }
    if is_terminal {
        return 3;
    }
    if seq <= last_seq {
        return 0;
    }
    if seq != last_seq + 1 {
        return 4;
    }
    if payload_negative {
        return 5;
    }
    6
}

/// Dart `rehydrate` combination validity. Status is the wire value or empty
/// for null; unknown status returns None for Dart fallback.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_recovery_rehydrate_ok(
    canonical_client_id: bool,
    valid_turn_id: bool,
    has_turn_id: bool,
    status: String,
    last_seq: i32,
    event_payload_bytes: i32,
    terminal_event_recorded: bool,
    has_terminal_result: bool,
    has_failure: bool,
    ack_uncertain: bool,
) -> Option<bool> {
    let terminal = if status.is_empty() {
        None
    } else {
        Some(recovery_status_terminal(&status)?)
    };
    let is_terminal = terminal == Some(true);
    let structurally_valid = canonical_client_id
        && valid_turn_id
        && last_seq >= 0
        && event_payload_bytes >= 0
        && (!terminal_event_recorded || (is_terminal && has_turn_id && last_seq > 0))
        && (!has_terminal_result
            || (is_terminal && has_turn_id && last_seq > 0 && !has_failure))
        && (status != "completed" || has_failure || has_terminal_result)
        && (has_turn_id || (status.is_empty() && last_seq == 0))
        && (!status.is_empty() || last_seq == 0)
        && (!has_failure || !ack_uncertain);
    let active_combination = has_failure
        || ((has_turn_id || ack_uncertain)
            && (!status.is_empty() || ack_uncertain)
            && !(is_terminal && ack_uncertain));
    Some(structurally_valid && active_combination)
}

/// Dart `_terminalResultFromEvents`: fold ordered message events into the
/// terminal assistant text. Returns JSON object, empty string for none,
/// None for Dart fallback on unexpected shapes.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_terminal_result_plan(events_json: String) -> Option<String> {
    let mut events: Vec<serde_json::Value> = serde_json::from_str(&events_json).ok()?;
    events.sort_by_key(|e| e.get("seq").and_then(|v| v.as_i64()).unwrap_or(0));
    let mut message_id: Option<String> = None;
    let mut text = String::new();
    for event in &events {
        let kind = event.get("type").and_then(|v| v.as_str())?;
        let mid = event.get("message_id").and_then(|v| v.as_str())?;
        match kind {
            "message.start" => {
                if message_id.as_deref() != Some(mid) {
                    text.clear();
                }
                message_id = Some(mid.to_string());
            }
            "message.delta" => {
                if message_id.as_deref() != Some(mid) {
                    message_id = Some(mid.to_string());
                    text.clear();
                }
                text.push_str(event.get("text").and_then(|v| v.as_str())?);
            }
            "message.complete" => {
                message_id = Some(mid.to_string());
                text = event.get("text").and_then(|v| v.as_str())?.to_string();
            }
            "turn.status" => {}
            _ => return None,
        }
    }
    match message_id {
        None => Some(String::new()),
        Some(mid) => Some(
            serde_json::json!({"message_id": mid, "text": text}).to_string(),
        ),
    }
}

#[cfg(test)]
mod tests {
    use super::*;



    #[test]
    fn terminal_result_plan_matches_dart() {
        let ev = r#"[{"seq":2,"type":"message.delta","message_id":"m1","text":"lo"},{"seq":1,"type":"message.start","message_id":"m1"},{"seq":3,"type":"turn.status","message_id":"m1"}]"#;
        assert_eq!(gateway_terminal_result_plan(ev.into()).unwrap(), r#"{"message_id":"m1","text":"lo"}"#);
        assert_eq!(gateway_terminal_result_plan("[]".into()), Some(String::new()));
        assert_eq!(gateway_terminal_result_plan(r#"[{"seq":1,"type":"x","message_id":"m"}]"#.into()), None);
    }

    #[test]
    fn recovery_plans_match_dart() {
        assert_eq!(gateway_recovery_transition_allowed("accepted".into(), "running".into()), Some(true));
        assert_eq!(gateway_recovery_transition_allowed("accepted".into(), "completed".into()), Some(false));
        assert_eq!(gateway_recovery_transition_allowed("completed".into(), "completed".into()), Some(true));
        assert_eq!(gateway_recovery_transition_allowed("x".into(), "running".into()), None);
        assert_eq!(gateway_recovery_ack_plan(false, true, true, 5, 5, Some("running".into()), "completed".into(), false), Some(7));
        assert_eq!(gateway_recovery_ack_plan(false, true, true, 6, 5, None, "running".into(), false), Some(4));
        assert_eq!(gateway_recovery_ack_plan(true, false, false, 0, 9, None, "running".into(), false), Some(0));
        assert_eq!(gateway_recovery_event_plan(false, true, 0, false, 3, 1, false), 4);
        assert_eq!(gateway_recovery_event_plan(false, true, 1, true, 3, 1, false), 0);
        assert_eq!(gateway_recovery_event_plan(false, true, 0, false, 2, 1, true), 5);
        assert_eq!(gateway_recovery_rehydrate_ok(true, true, true, "running".into(), 2, 0, false, false, false, false), Some(true));
        assert_eq!(gateway_recovery_rehydrate_ok(true, true, false, "".into(), 0, 0, false, false, false, true), Some(true));
        assert_eq!(gateway_recovery_rehydrate_ok(true, true, false, "running".into(), 0, 0, false, false, false, false), Some(false));
    }

    #[test]
    fn interrupt_result_ok_matches_dart() {
        let ok = r#"{"automatic_resubmit":false,"client_turn_id":"c1","turn_id":"t1","status":"interrupted","last_seq":5}"#;
        assert_eq!(gateway_interrupt_result_ok(ok.into(), "c1".into(), Some("t1".into()), 5), Some(true));
        assert_eq!(gateway_interrupt_result_ok(ok.into(), "c1".into(), None, 6), Some(false));
        assert_eq!(gateway_interrupt_result_ok(r#"{"automatic_resubmit":true}"#.into(), "c1".into(), None, 0), Some(false));
    }

    #[test]
    fn state_bytes_within_capability_matches_dart() {
        // Reserve held back before a terminal event.
        assert!(gateway_state_bytes_within_capability(80, false, 100, 20));
        assert!(!gateway_state_bytes_within_capability(81, false, 100, 20));
        // Full budget once terminal is recorded.
        assert!(gateway_state_bytes_within_capability(100, true, 100, 20));
        assert!(!gateway_state_bytes_within_capability(101, true, 100, 20));
        // Reserve larger than the budget allows nothing, not even zero bytes
        // past the negative allowance check.
        assert!(!gateway_state_bytes_within_capability(0, false, 10, 20));
    }

    #[test]
    fn bounded_event_outcome_matches_dart() {
        // Oversized single event fails closed regardless of sequence.
        assert_eq!(
            gateway_bounded_event_outcome(101, 1, 0, 101, false, false, 100, 1000, 0),
            0
        );
        // Newly accepted within budget.
        assert_eq!(
            gateway_bounded_event_outcome(50, 1, 0, 50, false, false, 100, 100, 20),
            1
        );
        // Newly accepted over the reserve-adjusted budget fails closed.
        assert_eq!(
            gateway_bounded_event_outcome(50, 2, 1, 81, false, false, 100, 100, 20),
            0
        );
        // Terminal event recorded: reserve released.
        assert_eq!(
            gateway_bounded_event_outcome(50, 2, 1, 100, true, false, 100, 100, 20),
            1
        );
        // Duplicate/gap (not newly accepted) returns the applied state even
        // over budget; Dart charges it zero payload bytes.
        assert_eq!(
            gateway_bounded_event_outcome(50, 1, 5, 999, false, false, 100, 100, 20),
            1
        );
        // Already fail-closed result is returned as-is.
        assert_eq!(
            gateway_bounded_event_outcome(50, 6, 5, 999, false, true, 100, 100, 20),
            1
        );
    }

    #[test]
    fn bounded_snapshot_ok_matches_dart() {
        assert!(gateway_bounded_snapshot_ok(Some("halo".into()), 4));
        // UTF-8 bytes, not characters: é is two bytes.
        assert!(!gateway_bounded_snapshot_ok(Some("hé".into()), 2));
        assert!(gateway_bounded_snapshot_ok(Some("hé".into()), 3));
        assert!(!gateway_bounded_snapshot_ok(None, 100));
    }
    #[test]
    fn coordinator_validators_match_dart() {
        assert!(gateway_canonical_v4_uuid("00000000-0000-4000-8000-000000000001".into()));
        assert!(!gateway_canonical_v4_uuid("00000000-0000-1000-8000-000000000001".into()));
        assert!(gateway_canonical_persisted_uuid("00000000-0000-1000-8000-000000000001".into()));
        assert!(gateway_ambiguous_failure("Timeout".into(), None));
        assert!(gateway_ambiguous_failure("x".into(), Some("socket_error".into())));
        assert!(!gateway_ambiguous_failure("x".into(), Some("invalid".into())));
        assert!(gateway_capability_supported(true, Some(100), Some(20)));
        assert!(!gateway_capability_supported(true, Some(100), None));
        assert_eq!(gateway_bounded_identity("abc".into()), Some(true));
        assert_eq!(gateway_bounded_identity("a\u{7f}b".into()), Some(false));
        assert!(gateway_lower_hex_digest("a".repeat(64)));
        assert_eq!(gateway_valid_media_type("image/png".into()), Some(true));
        assert_eq!(gateway_valid_media_type("image/PNG".into()), Some(false));
        let frame = r#"{"params":{"type":"gateway.ready","payload":{}}}"#;
        assert!(gateway_ready_failure_allows_legacy("missingProtocol".into(), frame.into()));
        assert!(gateway_ready_lacks_recovery_cleanly("missingCapability".into(), frame.into()));
        assert!(!gateway_ready_failure_allows_legacy("none".into(), frame.into()));
    }

    #[test]
    fn turn_core_plans_match_dart() {
        assert!(gateway_settle_decision(true, false, false));
        assert!(gateway_settle_decision(false, true, true));
        assert!(!gateway_settle_decision(false, true, false));
        assert!(!gateway_settle_decision(false, false, true));
        assert_eq!(gateway_tombstone_evict_plan(r#"["a","b","c"]"#.into(), 2).as_deref(), Some(r#"["a"]"#));
        assert_eq!(gateway_tombstone_evict_plan(r#"["a"]"#.into(), 2).as_deref(), Some("[]"));
        let tomb = r#"[{"key":"c1","turn_id":"t1"},{"key":"c2","turn_id":"t2"}]"#;
        assert_eq!(gateway_client_turn_lookup_plan(r#"{"t2":"cx"}"#.into(), tomb.into(), r#""t2""#.into()).as_deref(), Some("cx"));
        assert_eq!(gateway_client_turn_lookup_plan("{}".into(), tomb.into(), r#""t1""#.into()).as_deref(), Some("c1"));
        assert_eq!(gateway_client_turn_lookup_plan("{}".into(), tomb.into(), "7".into()).as_deref(), Some(""));
        let digest = "a".repeat(64);
        let ok = format!(r#"{{"attached":true,"attachment_id":"att1","sha256":"{digest}","byte_length":5,"media_type":"image/png"}}"#);
        assert!(gateway_attachment_receipt_plan(ok, 5).unwrap().contains("att1"));
        assert_eq!(gateway_attachment_receipt_plan(r#"{"attached":true,"path":"x"}"#.into(), 5).as_deref(), Some("invalid"));
        assert_eq!(gateway_attachment_receipt_plan(r#"{"attached":false}"#.into(), 5).as_deref(), Some("invalid"));
        let input = r#"{"rows":[{"id":"a","kind":"image","byte_length":10,"staged_identical":true,"generation":3}],"transport_generation":3,"supported":true,"max_attachments":4,"max_image_bytes":20,"max_file_bytes":20,"max_registry_bytes":15}"#;
        assert_eq!(gateway_validated_attachments_plan(input.into()), Some(0));
        let dup = r#"{"rows":[{"id":"a","kind":"file","byte_length":1,"staged_identical":true,"generation":3},{"id":"a","kind":"file","byte_length":1,"staged_identical":true,"generation":3}],"transport_generation":3,"supported":true,"max_attachments":4,"max_image_bytes":20,"max_file_bytes":20,"max_registry_bytes":15}"#;
        assert_eq!(gateway_validated_attachments_plan(dup.into()), Some(2));
        let over = r#"{"rows":[{"id":"a","kind":"file","byte_length":10,"staged_identical":true,"generation":3},{"id":"b","kind":"file","byte_length":10,"staged_identical":true,"generation":3}],"transport_generation":3,"supported":true,"max_attachments":4,"max_image_bytes":20,"max_file_bytes":20,"max_registry_bytes":15}"#;
        assert_eq!(gateway_validated_attachments_plan(over.into()), Some(3));
        assert_eq!(gateway_validated_attachments_plan(r#"{"rows":[],"supported":false}"#.into()), Some(0));
    }
}
