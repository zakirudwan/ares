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

#[cfg(test)]
mod tests {
    use super::*;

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
}
