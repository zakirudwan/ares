//! Pure journal codec validators from `gateway_turn_journal.dart`.
//! Storage, secure-storage keys, serialization queue and writes stay Dart.

fn bounded(value: &str, max_utf16: usize) -> Option<bool> {
    // Dart trim() is Unicode-aware; a non-ASCII edge char stays Dart's call.
    let first = value.chars().next();
    let last = value.chars().next_back();
    if first.is_some_and(|c| !c.is_ascii()) || last.is_some_and(|c| !c.is_ascii()) {
        return None;
    }
    let trimmed = value.trim_matches(|c: char| c.is_ascii_whitespace());
    Some(
        !value.is_empty()
            && value.encode_utf16().count() <= max_utf16
            && trimmed == value
            && !value.chars().any(|c| (c as u32) < 32),
    )
}

/// Dart `_boundedIdentity` (256 UTF-16 units). None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_bounded_identity(value: String) -> Option<bool> {
    bounded(&value, 256)
}

/// Dart `_boundedReference` (1024 UTF-16 units). None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_bounded_reference(value: String) -> Option<bool> {
    bounded(&value, 1024)
}

/// Dart `_lowerHexDigest`: exactly 64 lowercase hex chars.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_lower_hex_digest(value: String) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// Dart `_canonicalUuid`: lowercase, version 1-8, variant 89ab, not nil.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_canonical_uuid(value: String) -> bool {
    if value == "00000000-0000-0000-0000-000000000000" || value.len() != 36 {
        return false;
    }
    let b = value.as_bytes();
    let hex = |i: usize| b[i].is_ascii_digit() || (b'a'..=b'f').contains(&b[i]);
    [8, 13, 18, 23].iter().all(|&i| b[i] == b'-')
        && (0..36)
            .filter(|i| ![8, 13, 18, 23].contains(i))
            .all(hex)
        && (b'1'..=b'8').contains(&b[14])
        && matches!(b[19], b'8' | b'9' | b'a' | b'b')
}

/// Dart `_journalScopeIdentity`: jsonEncode of the three scope parts.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_scope_identity(
    connection_id: String,
    endpoint_digest: String,
    local_session_id: String,
) -> Option<String> {
    serde_json::to_string(&vec![connection_id, endpoint_digest, local_session_id]).ok()
}

/// Dart `_journalTransitionAllowed` on wire status names.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_transition_allowed(from: String, to: String) -> bool {
    let terminal = |s: &str| matches!(s, "completed" | "failed" | "interrupted");
    if from == to {
        return true;
    }
    if terminal(&from) {
        return false;
    }
    if terminal(&to) {
        return true;
    }
    matches!(
        (from.as_str(), to.as_str()),
        ("accepted", "running") | ("running", "waiting_input") | ("waiting_input", "running")
    )
}

/// Dart `_hasLegacySchema`: encoded journal is a v1/v2 schema map.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_has_legacy_schema(encoded: Option<String>) -> bool {
    let Some(encoded) = encoded else { return false };
    let Ok(value) = serde_json::from_str::<serde_json::Value>(&encoded) else {
        return false;
    };
    matches!(
        value.get("schema").and_then(|s| s.as_str()),
        Some("hermes.android.turn-journal.v2") | Some("hermes.android.turn-journal.v1")
    )
}


/// Dart `GatewayTurnJournalEntry` factory invariants (excluding the
/// bounded-identity/uuid checks, which are already Rust above). Input JSON:
/// status wire or null, has_turn_id, last_seq, event_payload_bytes,
/// terminal_event_recorded, has_terminal_result, ack_uncertain,
/// has_failure, updated_at_epoch_ms. None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_entry_invariants_ok(input_json: String) -> Option<bool> {
    let v: serde_json::Value = serde_json::from_str(&input_json).ok()?;
    let status = match v.get("status")? {
        serde_json::Value::Null => None,
        serde_json::Value::String(s) => Some(s.as_str()),
        _ => return None,
    };
    let terminal = matches!(status, Some("completed" | "failed" | "interrupted"));
    let b = |k: &str| v.get(k)?.as_bool();
    let n = |k: &str| v.get(k)?.as_i64();
    let has_turn_id = b("has_turn_id")?;
    let last_seq = n("last_seq")?;
    let bytes = n("event_payload_bytes")?;
    let recorded = b("terminal_event_recorded")?;
    let has_result = b("has_terminal_result")?;
    let ack = b("ack_uncertain")?;
    let has_failure = b("has_failure")?;
    let updated = n("updated_at_epoch_ms")?;
    Some(
        !(last_seq < 0
            || bytes < 0
            || (recorded && (!terminal || !has_turn_id || last_seq == 0))
            || (has_result
                && (!terminal || !has_turn_id || last_seq == 0 || ack || has_failure))
            || (status == Some("completed") && !has_failure && !has_result)
            || (has_failure && ack)
            || updated <= 0),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bounded_matches_dart() {
        assert_eq!(journal_bounded_identity("abc".into()), Some(true));
        assert_eq!(journal_bounded_identity("".into()), Some(false));
        assert_eq!(journal_bounded_identity(" abc".into()), Some(false));
        assert_eq!(journal_bounded_identity("a\u{1}b".into()), Some(false));
        assert_eq!(journal_bounded_identity("x".repeat(257)), Some(false));
        assert_eq!(journal_bounded_reference("x".repeat(257)), Some(true));
        assert_eq!(journal_bounded_identity("\u{2003}abc".into()), None);
    }

    #[test]
    fn digest_and_uuid_match_dart() {
        assert!(journal_lower_hex_digest("a".repeat(64)));
        assert!(!journal_lower_hex_digest("A".repeat(64)));
        assert!(!journal_lower_hex_digest("a".repeat(63)));
        assert!(journal_canonical_uuid(
            "00000000-0000-4000-8000-000000000001".into()
        ));
        assert!(!journal_canonical_uuid(
            "00000000-0000-0000-0000-000000000000".into()
        ));
        assert!(!journal_canonical_uuid(
            "00000000-0000-9000-8000-000000000001".into()
        ));
    }

    #[test]
    fn scope_transition_legacy_match_dart() {
        assert_eq!(
            journal_scope_identity("c".into(), "d".into(), "s".into()).as_deref(),
            Some(r#"["c","d","s"]"#)
        );
        assert!(journal_transition_allowed("accepted".into(), "running".into()));
        assert!(journal_transition_allowed("running".into(), "failed".into()));
        assert!(!journal_transition_allowed("completed".into(), "running".into()));
        assert!(!journal_transition_allowed("accepted".into(), "waiting_input".into()));
        assert!(journal_has_legacy_schema(Some(
            r#"{"schema":"hermes.android.turn-journal.v2"}"#.into()
        )));
        assert!(!journal_has_legacy_schema(Some(
            r#"{"schema":"hermes.android.turn-journal.v4"}"#.into()
        )));
        assert!(!journal_has_legacy_schema(None));
        assert!(!journal_has_legacy_schema(Some("nope".into())));
    }

    #[test]
    fn entry_invariants_match_dart() {
        let ok = r#"{"status":"running","has_turn_id":true,"last_seq":1,"event_payload_bytes":0,"terminal_event_recorded":false,"has_terminal_result":false,"ack_uncertain":false,"has_failure":false,"updated_at_epoch_ms":1}"#;
        assert_eq!(journal_entry_invariants_ok(ok.into()), Some(true));
        let bad = ok.replace(r#""status":"running""#, r#""status":"completed""#);
        assert_eq!(journal_entry_invariants_ok(bad), Some(false));
        assert_eq!(journal_entry_invariants_ok("{}".into()), None);
    }
}
