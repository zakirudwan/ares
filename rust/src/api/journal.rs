//! Pure journal codec validators from `gateway_turn_journal.dart`.
//! Storage, secure-storage keys, serialization queue and writes stay Dart.

use serde_json::{Map, Value};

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

/// Dart `_compact` plan: retention, overflow eviction (safe terminal first,
/// then last-resort stale/quarantined), and binding eviction. Output JSON
/// entry_order/binding_order of kept ids, or throw true when Dart would
/// raise GatewayTurnJournalException. Duplicate updated timestamps return
/// None because Dart List.sort is unstable on ties. Writes and the
/// secure-storage key stay Dart; no dual-write.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn journal_compact_plan(
    entries_json: String,
    bindings_json: String,
    now_ms: String,
    protected_binding: Option<String>,
    max_entries: i32,
    max_bindings: i32,
    terminal_retention_ms: i32,
    active_retention_ms: i32,
) -> Option<String> {
    let now: i64 = now_ms.parse().ok()?;
    let entries_v: Value = serde_json::from_str(&entries_json).ok()?;
    let bindings_v: Value = serde_json::from_str(&bindings_json).ok()?;
    #[derive(Clone)]
    struct E { id: String, binding: String, updated: i64, terminal: bool, ack: bool, failure: bool }
    let mut entries: Vec<E> = Vec::new();
    for e in entries_v.as_array()? {
        entries.push(E {
            id: e.get("id")?.as_str()?.into(),
            binding: e.get("binding")?.as_str()?.into(),
            updated: e.get("updated")?.as_i64()?,
            terminal: e.get("terminal")?.as_bool()?,
            ack: e.get("ack")?.as_bool()?,
            failure: e.get("failure")?.as_bool()?,
        });
    }
    #[derive(Clone)]
    struct B { id: String, updated: i64 }
    let mut bindings: Vec<B> = Vec::new();
    for b in bindings_v.as_array()? {
        bindings.push(B {
            id: b.get("id")?.as_str()?.into(),
            updated: b.get("updated")?.as_i64()?,
        });
    }
    let dup = |mut v: Vec<i64>| { v.sort_unstable(); v.windows(2).any(|w| w[0] == w[1]) };
    if dup(entries.iter().map(|e| e.updated).collect())
        || dup(bindings.iter().map(|b| b.updated).collect())
    {
        return None;
    }
    entries.retain(|e| {
        let age = now - e.updated;
        !(age >= 0 && e.terminal && !e.ack && !e.failure
            && age > i64::from(terminal_retention_ms))
    });
    entries.sort_by_key(|e| std::cmp::Reverse(e.updated));
    if entries.len() > max_entries as usize {
        let remove_count = entries.len() - max_entries as usize;
        let mut removable: Vec<E> = entries.iter()
            .filter(|e| e.terminal && !e.ack && !e.failure).cloned().collect();
        removable.sort_by_key(|e| e.updated);
        let mut evictable = removable;
        if evictable.len() < remove_count {
            let ids: Vec<&str> = evictable.iter().map(|e| e.id.as_str()).collect();
            let mut stale: Vec<E> = entries.iter()
                .filter(|e| !ids.contains(&e.id.as_str())
                    && (e.failure || now - e.updated > i64::from(active_retention_ms)))
                .cloned().collect();
            stale.sort_by_key(|e| e.updated);
            evictable.extend(stale.into_iter().take(remove_count - evictable.len()));
        }
        if evictable.len() < remove_count {
            return Some(r#"{"throw":true}"#.into());
        }
        let remove: Vec<String> = evictable.iter().take(remove_count).map(|e| e.id.clone()).collect();
        entries.retain(|e| !remove.contains(&e.id));
    }
    bindings.sort_by_key(|b| std::cmp::Reverse(b.updated));
    if bindings.len() > max_bindings as usize {
        let referenced: Vec<&str> = entries.iter().map(|e| e.binding.as_str()).collect();
        let mut removable: Vec<B> = bindings.iter()
            .filter(|b| !referenced.contains(&b.id.as_str())
                && Some(&b.id) != protected_binding.as_ref())
            .cloned().collect();
        removable.sort_by_key(|b| b.updated);
        let remove_count = bindings.len() - max_bindings as usize;
        if removable.len() < remove_count {
            return Some(r#"{"throw":true}"#.into());
        }
        let remove: Vec<String> = removable.iter().take(remove_count).map(|b| b.id.clone()).collect();
        bindings.retain(|b| !remove.contains(&b.id));
    }
    let mut out = Map::new();
    out.insert("entry_order".into(), Value::Array(entries.iter().map(|e| Value::String(e.id.clone())).collect()));
    out.insert("binding_order".into(), Value::Array(bindings.iter().map(|b| Value::String(b.id.clone())).collect()));
    Some(Value::Object(out).to_string())
}


fn integer_numbers_only(value: &Value) -> bool {
    match value {
        Value::Number(n) => n.is_i64() || n.is_u64(),
        Value::Array(items) => items.iter().all(integer_numbers_only),
        Value::Object(map) => map.values().all(integer_numbers_only),
        _ => true,
    }
}

/// Dart `_writeData` encode plan (journal writer slice): the schema
/// envelope JSON, empty string when both lists are empty (Dart deletes
/// the slot), or the string too_large past the byte cap. The secure
/// storage write/read-back/rollback itself stays Dart, single writer.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_encode_plan(
    bindings_json: String,
    entries_json: String,
    schema: String,
    max_encoded_bytes: i32,
) -> Option<String> {
    let bindings: Value = serde_json::from_str(&bindings_json).ok()?;
    let entries: Value = serde_json::from_str(&entries_json).ok()?;
    if !integer_numbers_only(&bindings) || !integer_numbers_only(&entries) {
        return None;
    }
    let bindings = bindings.as_array()?;
    let entries = entries.as_array()?;
    if bindings.is_empty() && entries.is_empty() {
        return Some(String::new());
    }
    let mut root = Map::new();
    root.insert("schema".into(), Value::String(schema));
    root.insert("bindings".into(), Value::Array(bindings.clone()));
    root.insert("entries".into(), Value::Array(entries.clone()));
    let encoded = Value::Object(root).to_string();
    if encoded.len() > max_encoded_bytes.max(0) as usize {
        return Some("too_large".into());
    }
    Some(encoded)
}

/// Dart `_readData` root validation plan: legacy_v3 flag as JSON, or the
/// string invalid. Per-binding/entry decoding stays Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn journal_read_root_plan(
    encoded: String,
    schema: String,
    legacy_schema: String,
    max_encoded_bytes: i32,
    max_bindings: i32,
    max_entries: i32,
) -> Option<String> {
    if encoded.len() > max_encoded_bytes.max(0) as usize {
        return Some("invalid".into());
    }
    let Ok(decoded) = serde_json::from_str::<Value>(&encoded) else {
        return Some("invalid".into());
    };
    let Some(root) = decoded.as_object() else {
        return Some("invalid".into());
    };
    let legacy = root.get("schema").and_then(Value::as_str) == Some(legacy_schema.as_str());
    let schema_ok = root.get("schema").and_then(Value::as_str) == Some(schema.as_str()) || legacy;
    let bindings = root.get("bindings").and_then(Value::as_array);
    let entries = root.get("entries").and_then(Value::as_array);
    let (Some(bindings), Some(entries)) = (bindings, entries) else {
        return Some("invalid".into());
    };
    if root.len() != 3
        || !schema_ok
        || bindings.len() > max_bindings.max(0) as usize
        || entries.len() > max_entries.max(0) as usize
    {
        return Some("invalid".into());
    }
    Some(format!(r#"{{"legacy_v3":{legacy}}}"#))
}


// ---- jr_* stateful plans (flag/code/count only) ----
// Ids, digests, hashes, paths and payload text never cross; Dart computes
// equality/cast/contains flags guarded and executes side effects.
// -1 declines to the Dart original.

macro_rules! jr_plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

jr_plan!(
    /// Poison entry gate, before scope validation: 0 throw ArgumentError,
    /// 1 proceed to scope validation.
    jr_poison_gate(is_fail_closed: bool) { i64::from(is_fail_closed) }
);
jr_plan!(
    /// Poison record plan: 0 return (already poisoned), 1 escalate to
    /// authority-wide (count >= max, never evict), 2 insert scope poison.
    jr_poison_plan(authority_poisoned: bool, scope_contains: bool, count: i64, max: i64) {
        if count < 0 || max <= 0 { return -1; }
        if authority_poisoned || scope_contains { 0 }
        else if count >= max { 1 } else { 2 }
    }
);
jr_plan!(
    /// Binding factory verdict over validator flags: 0 throw, 1 construct.
    jr_binding_ctor(conn_ok: bool, digest_ok: bool, local_ok: bool, uuid_ok: bool, stored_ok: bool, version: i64, updated: i64) {
        i64::from(conn_ok && digest_ok && local_ok && uuid_ok && stored_ok
            && version > 0 && updated > 0)
    }
);
jr_plan!(
    /// Binding JSON shape: exactly 7 keys, all allowed, type mask bits
    /// 1..64 for the five strings and two ints in declaration order.
    /// 0 throw journal exception, 1 construct (factory may still throw).
    jr_binding_json(key_count: i64, keys_all_allowed: bool, type_mask: i64) {
        if key_count < 0 || !(0..=127).contains(&type_mask) { return -1; }
        i64::from(key_count == 7 && keys_all_allowed && type_mask == 127)
    }
);
jr_plan!(
    /// Entry factory verdict: 0 throw, 1 construct. turn_bounded is
    /// guarded by has_turn.
    jr_entry_ctor(ref_ok: bool, uuid_ok: bool, has_turn: bool, turn_bounded: bool, invariants_ok: bool) {
        if turn_bounded && !has_turn { return -1; }
        i64::from(ref_ok && uuid_ok && (!has_turn || turn_bounded) && invariants_ok)
    }
);
jr_plan!(
    /// Entry JSON decode: 0 throw (key set), 1 throw (terminal result
    /// shape), 2 throw (field validation), 3 construct as-is, 4 construct
    /// legacy-unrecoverable completion (ack cleared, protocol failure).
    jr_entry_json(keys_all_accepted: bool, terminal_present: bool, terminal_is_map: bool, terminal_key_count: i64, terminal_keys_ok: bool, terminal_msg_string: bool, terminal_text_string: bool, status_present: bool, status_parsed: bool, status_completed: bool, failure_present: bool, failure_parsed: bool, binding_string: bool, client_string: bool, turn_present: bool, turn_string: bool, last_seq_int: bool, bytes_int: bool, recorded_bool: bool, ack_bool: bool, updated_int: bool, legacy_v3: bool) {
        if terminal_key_count < 0 { return -1; }
        if (status_parsed || status_completed) && !status_present { return -1; }
        if failure_parsed && !failure_present { return -1; }
        if turn_string && !turn_present { return -1; }
        if !keys_all_accepted { return 0; }
        if terminal_present && (!terminal_is_map || terminal_key_count != 2
            || !terminal_keys_ok || !terminal_msg_string || !terminal_text_string) {
            return 1;
        }
        if (status_present && !status_parsed)
            || (failure_present && !failure_parsed)
            || !binding_string || !client_string
            || (turn_present && !turn_string)
            || !last_seq_int || !bytes_int || !recorded_bool || !ack_bool
            || !updated_int {
            return 2;
        }
        if legacy_v3 && status_completed && !failure_present { 4 } else { 3 }
    }
);
jr_plan!(
    /// Upsert binding: 0 add, 1 throw (identity fields changed or version
    /// /updated went backwards; equal is allowed), 2 replace.
    jr_upsert_binding(has_index: bool, mobile_eq: bool, stored_eq: bool, version_lt: bool, updated_lt: bool) {
        if !has_index && (mobile_eq || stored_eq || version_lt || updated_lt) { return -1; }
        if !has_index { 0 }
        else if !mobile_eq || !stored_eq || version_lt || updated_lt { 1 } else { 2 }
    }
);
jr_plan!(
    /// Upsert entry: 0 throw (unknown binding), 1 validate then replace,
    /// 2 add.
    jr_upsert_entry(has_binding: bool, has_index: bool) {
        if !has_binding { 0 } else if has_index { 1 } else { 2 }
    }
);
jr_plan!(
    /// Read loop binding row: 0 throw, 1 accept.
    jr_read_dup(is_map: bool, already_present: bool) {
        if already_present && !is_map { return -1; }
        i64::from(is_map && !already_present)
    }
);
jr_plan!(
    /// Read loop entry row: 0 throw, 1 accept.
    jr_read_entry(is_map: bool, binding_known: bool, already_present: bool) {
        if (binding_known || already_present) && !is_map { return -1; }
        i64::from(is_map && binding_known && !already_present)
    }
);
jr_plan!(
    /// Read completion: 0 return data, 1 rewrite (legacy v3) then return.
    jr_read_final(legacy_v3: bool) { i64::from(legacy_v3) }
);
jr_plan!(
    /// Entry-update violation mask: 1 turn id changed, 2 last_seq went
    /// backwards, 4 payload bytes backwards, 8 terminal-recorded regressed,
    /// 16 terminal result changed, 32 updated backwards, 64 failure-frozen
    /// field changed, 128 status transition invalid, 256 terminal-frozen
    /// field changed. Dart throws on any nonzero mask, in original order
    /// groups; equality flags are Dart-computed and guarded.
    jr_validate_update(prev_turn_present: bool, turn_eq: bool, seq_lt: bool, bytes_lt: bool, prev_recorded: bool, next_recorded: bool, prev_result_present: bool, next_result_present: bool, result_same: bool, updated_lt: bool, prev_failure_present: bool, status_eq: bool, seq_eq: bool, bytes_eq: bool, recorded_eq: bool, result_same_or_both_null: bool, ack_eq: bool, failure_eq: bool, prev_status_present: bool, next_status_present: bool, transition_allowed: bool, prev_terminal: bool) {
        if result_same && !(prev_result_present && next_result_present) { return -1; }
        if transition_allowed && !(prev_status_present && next_status_present) { return -1; }
        if prev_terminal && !prev_status_present { return -1; }
        let mut mask = 0i64;
        if prev_turn_present && !turn_eq { mask |= 1; }
        if seq_lt { mask |= 2; }
        if bytes_lt { mask |= 4; }
        if prev_recorded && !next_recorded { mask |= 8; }
        if prev_result_present && (!next_result_present || !result_same) { mask |= 16; }
        if updated_lt { mask |= 32; }
        if prev_failure_present && !(turn_eq && status_eq && seq_eq && bytes_eq
            && recorded_eq && result_same_or_both_null && ack_eq && failure_eq) {
            mask |= 64;
        }
        if prev_status_present && (!next_status_present || !transition_allowed) {
            mask |= 128;
        }
        if prev_terminal && !(turn_eq && status_eq && seq_eq && bytes_eq
            && recorded_eq && result_same_or_both_null && ack_eq
            && (!prev_failure_present || failure_eq)) {
            mask |= 256;
        }
        mask
    }
);
jr_plan!(
    /// Write encode fallback: 0 delete slot (both empty), 1 write encoded,
    /// 2 throw too large.
    jr_write_plan(bindings_empty: bool, entries_empty: bool, encoded_len: i64, max_bytes: i64) {
        if encoded_len < 0 || max_bytes < 0 { return -1; }
        if bindings_empty && entries_empty { 0 }
        else if encoded_len > max_bytes { 2 } else { 1 }
    }
);
jr_plan!(
    /// Write target: 0 delete, 1 write.
    jr_write_target(has_encoded: bool) { i64::from(has_encoded) }
);
jr_plan!(
    /// Write rollback: 0 no rollback (previous value unknown; a failed
    /// first read must not delete), 1 delete, 2 rewrite previous.
    jr_write_rollback(previous_read: bool, previous_null: bool) {
        if !previous_read { 0 } else if previous_null { 1 } else { 2 }
    }
);
jr_plan!(
    /// Legacy purge by stage (0 initial, 1 after deleteLegacy verify,
    /// 2 after delete-current verify): 0 return encoded, 1 purge legacy,
    /// 2 throw, 3 purge incompatible current, 4 throw stop-always.
    jr_legacy_purge(stage: i64, encoded_too_large: bool, has_v1: bool, has_incompatible: bool, still_present: bool) {
        if !(0..=2).contains(&stage) { return -1; }
        match stage {
            0 => {
                if still_present { return -1; }
                if encoded_too_large { 2 }
                else if !has_v1 && !has_incompatible { 0 }
                else if has_v1 { 1 } else { 3 }
            }
            1 => if still_present { 2 } else if has_incompatible { 3 } else { 4 },
            _ => if still_present { 2 } else { 4 },
        }
    }
);
jr_plan!(
    /// Scope constructor verdict: 0 throw ArgumentError, 1 identity.
    jr_scope_ctor(conn_ok: bool, digest_ok: bool, local_ok: bool) {
        i64::from(conn_ok && digest_ok && local_ok)
    }
);
jr_plan!(
    /// Load-binding probe result: 0 null, 1 found binding.
    jr_load_binding(found: bool) { i64::from(found) }
);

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
    #[test]
    fn compact_plan_matches_dart() {
        // Old terminal entry dropped by retention; order newest first.
        let plan = journal_compact_plan(
            r#"[{"id":"old","binding":"b1","updated":1,"terminal":true,"ack":false,"failure":false},{"id":"new","binding":"b1","updated":100000000,"terminal":false,"ack":false,"failure":false}]"#.into(),
            r#"[{"id":"b1","updated":5}]"#.into(),
            "100000001".into(), None, 64, 64, 86_400_000, 604_800_000,
        ).unwrap();
        assert_eq!(plan, r#"{"entry_order":["new"],"binding_order":["b1"]}"#);
        // Overflow of young ack-uncertain entries throws (backpressure).
        let entries: Vec<String> = (0..65).map(|i| format!(
            r#"{{"id":"e{i}","binding":"b1","updated":{},"terminal":false,"ack":true,"failure":false}}"#, 1000 + i)).collect();
        let plan = journal_compact_plan(
            format!("[{}]", entries.join(",")),
            "[]".into(), "2000".into(), None, 64, 64, 86_400_000, 604_800_000,
        ).unwrap();
        assert_eq!(plan, r#"{"throw":true}"#);
        // Tie timestamps fall back to Dart.
        assert_eq!(journal_compact_plan(
            r#"[{"id":"a","binding":"b","updated":1,"terminal":false,"ack":false,"failure":false},{"id":"c","binding":"b","updated":1,"terminal":false,"ack":false,"failure":false}]"#.into(),
            "[]".into(), "2000".into(), None, 64, 64, 86_400_000, 604_800_000,
        ), None);
    }

    #[test]
    fn journal_writer_plans_match_dart() {
        assert_eq!(journal_encode_plan("[]".into(), "[]".into(), "v4".into(), 1024).as_deref(), Some(""));
        assert_eq!(
            journal_encode_plan(r#"[{"id":"b"}]"#.into(), "[]".into(), "v4".into(), 1024).as_deref(),
            Some(r#"{"schema":"v4","bindings":[{"id":"b"}],"entries":[]}"#)
        );
        assert_eq!(journal_encode_plan(r#"[{"id":"b"}]"#.into(), "[]".into(), "v4".into(), 4).as_deref(), Some("too_large"));
        assert_eq!(journal_encode_plan(r#"[{"x":1.5}]"#.into(), "[]".into(), "v4".into(), 1024), None);
        let root = r#"{"schema":"v3","bindings":[],"entries":[]}"#;
        assert_eq!(journal_read_root_plan(root.into(), "v4".into(), "v3".into(), 1024, 64, 64).as_deref(), Some(r#"{"legacy_v3":true}"#));
        assert_eq!(journal_read_root_plan(r#"{"schema":"v9","bindings":[],"entries":[]}"#.into(), "v4".into(), "v3".into(), 1024, 64, 64).as_deref(), Some("invalid"));
        assert_eq!(journal_read_root_plan("[]".into(), "v4".into(), "v3".into(), 1024, 64, 64).as_deref(), Some("invalid"));
        assert_eq!(journal_read_root_plan("not json".into(), "v4".into(), "v3".into(), 1024, 64, 64).as_deref(), Some("invalid"));
    }

    #[test]
    fn jr_plans_match_dart() {
        assert_eq!(jr_poison_gate(false), 0);
        assert_eq!(jr_poison_plan(false, false, 64, 64), 1);
        assert_eq!(jr_poison_plan(false, false, 63, 64), 2);
        assert_eq!(jr_poison_plan(true, false, 0, 64), 0);
        assert_eq!(jr_binding_ctor(true, true, true, true, true, 1, 1), 1);
        assert_eq!(jr_binding_json(7, true, 127), 1);
        assert_eq!(jr_binding_json(6, true, 127), 0);
        assert_eq!(jr_entry_ctor(true, true, false, false, true), 1);
        // Legacy completed without failure -> unrecoverable construction.
        assert_eq!(jr_entry_json(true, false, false, 0, false, false, false, true, true, true, false, false, true, true, false, false, true, true, true, true, true, true), 4);
        assert_eq!(jr_entry_json(false, false, false, 0, false, false, false, false, false, false, false, false, true, true, false, false, true, true, true, true, true, false), 0);
        // Equal version/updated upsert is allowed.
        assert_eq!(jr_upsert_binding(true, true, true, false, false), 2);
        assert_eq!(jr_upsert_binding(true, true, true, true, false), 1);
        assert_eq!(jr_upsert_entry(false, true), 0);
        assert_eq!(jr_read_dup(true, true), 0);
        assert_eq!(jr_read_entry(true, false, false), 0);
        // Clean update mask 0; seq regression bit 2; failure-frozen bit 64.
        assert_eq!(jr_validate_update(true, true, false, false, false, false, false, false, false, false, false, true, true, true, true, true, true, true, true, true, true, false), 0);
        assert_eq!(jr_validate_update(false, true, true, false, false, false, false, false, false, false, false, true, false, true, true, true, true, true, false, false, false, false), 2);
        assert_eq!(jr_validate_update(false, true, false, false, false, false, false, false, false, false, true, true, true, true, true, true, false, true, false, false, false, false), 64);
        assert_eq!(jr_write_plan(true, true, 0, 10), 0);
        assert_eq!(jr_write_plan(false, true, 11, 10), 2);
        // Failed first read: no rollback delete.
        assert_eq!(jr_write_rollback(false, true), 0);
        assert_eq!(jr_write_rollback(true, true), 1);
        assert_eq!(jr_legacy_purge(0, false, false, false, false), 0);
        assert_eq!(jr_legacy_purge(0, false, true, true, false), 1);
        assert_eq!(jr_legacy_purge(1, false, true, true, false), 3);
        assert_eq!(jr_legacy_purge(2, false, true, true, false), 4);
        assert_eq!(jr_scope_ctor(true, false, true), 0);
    }
}
