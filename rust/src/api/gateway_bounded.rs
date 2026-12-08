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
}
