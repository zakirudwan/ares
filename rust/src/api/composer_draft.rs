//! Decision plans for `composer_draft_store.dart`.
//! Flag/code/count only: connection/session/profile ids, keys, draft text
//! and recovery proof hashes never cross; Dart computes equality/contains
//! flags inside the same serialized queue and executes every effect.
//! A plan of -1 (impossible flag combination) declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// 0 return not current, 1 return alias failed, 2 transfer owner,
    /// 3 no transfer.
    cdr_handoff(is_current: bool, key_eq_canonical: bool, participant_match: bool) {
        if key_eq_canonical && !is_current { return -1; }
        if participant_match && !(is_current && key_eq_canonical) { return -1; }
        if !is_current { 0 }
        else if !key_eq_canonical { 1 }
        else if participant_match { 2 } else { 3 }
    }
);
plan!(
    /// 0 return no raw list, 1 return not found, 2 set default owner,
    /// 3 migrate keys.
    cdr_migrate_owner(has_explicit: bool, raw_nonnull: bool, found: bool, owner_nonnull: bool) {
        if raw_nonnull && has_explicit { return -1; }
        if found && !(!has_explicit && raw_nonnull) { return -1; }
        if owner_nonnull && !(has_explicit || found) { return -1; }
        if !has_explicit && !raw_nonnull { 0 }
        else if !has_explicit && !found { 1 }
        else if !owner_nonnull { 2 } else { 3 }
    }
);
plan!(
    /// 0 skip key, 1 copy and remove, 2 remove only.
    cdr_migrate_newchat(decoded_nonnull: bool, decoded_match: bool, existing_nonnull: bool, target_exists: bool) {
        if decoded_match && !decoded_nonnull { return -1; }
        if (existing_nonnull || target_exists) && !decoded_match { return -1; }
        if !decoded_match { 0 }
        else if existing_nonnull && !target_exists { 1 } else { 2 }
    }
);
plan!(
    /// Prefix 0 draft, 1 alias, 2 written, 3 recovery, 4 held, 5 other.
    /// 0 skip, 1 copy bool and remove, 2 copy string and remove,
    /// 3 remove only.
    cdr_migrate_key(prefix_code: i64, decoded_nonnull: bool, starts_marker: bool, target_exists: bool, value_nonnull: bool) {
        if !(0..=5).contains(&prefix_code) { return -1; }
        if decoded_nonnull && prefix_code == 5 { return -1; }
        if starts_marker && !decoded_nonnull { return -1; }
        if target_exists && !starts_marker { return -1; }
        if value_nonnull && !(starts_marker && !target_exists) { return -1; }
        if !starts_marker { 0 }
        else if !target_exists && value_nonnull {
            if prefix_code == 2 { 1 } else { 2 }
        } else { 3 }
    }
);
plan!(
    /// 0 return key, 1 follow alias, 2 throw cyclic.
    cdr_resolve_step(seen_added: bool, has_target: bool) {
        if has_target && !seen_added { return -1; }
        if !seen_added { 2 } else if has_target { 1 } else { 0 }
    }
);
plan!(
    /// 0 return not current, 1 return same key, 2 copy draft/recovery,
    /// 3 no copy.
    cdr_bind_gate(is_current_false: bool, local_eq_stored: bool, canonical_exists: bool, draft_nonnull: bool, local_marker_true: bool) {
        if local_eq_stored && is_current_false { return -1; }
        if canonical_exists && !(!is_current_false && !local_eq_stored) { return -1; }
        let copy_zone = !is_current_false && !local_eq_stored && !canonical_exists;
        if draft_nonnull && !copy_zone { return -1; }
        if local_marker_true && !(copy_zone && !draft_nonnull) { return -1; }
        if is_current_false { 0 }
        else if local_eq_stored { 1 }
        else if draft_nonnull || local_marker_true { 2 } else { 3 }
    }
);
plan!(
    /// 0 throw alias not committed, 1 continue owner/held.
    cdr_bind_publish(is_current_false: bool, alias_saved: bool) {
        if alias_saved && is_current_false { return -1; }
        i64::from(alias_saved)
    }
);
plan!(
    /// 0 alias committed keep copy, 1 restore stored/marker then return,
    /// 2 return without restore.
    cdr_bind_rollback(alias_committed: bool, copied: bool) {
        if copied && alias_committed { return -1; }
        if alias_committed { 0 } else if copied { 1 } else { 2 }
    }
);
plan!(
    /// 0 keep stored owner, 1 set owner zero, 2 set local owner.
    cdr_bind_owner(has_stored_owner: bool, canonical_exists: bool, has_local_owner: bool) {
        if has_local_owner && (has_stored_owner || canonical_exists) { return -1; }
        if has_stored_owner { 0 }
        else if has_local_owner { 2 } else { 1 }
    }
);
plan!(
    /// 0 null proof, 1 null empty, 2 return value.
    cdr_read_route(has_expected_scope: bool, value_nonnull: bool, stamp_matches: bool, value_nonempty: bool) {
        if stamp_matches && !(has_expected_scope && value_nonnull) { return -1; }
        if value_nonempty && !value_nonnull { return -1; }
        if has_expected_scope && value_nonnull && !stamp_matches { 0 }
        else if !value_nonempty { 1 } else { 2 }
    }
);
plan!(
    /// 0 return not current, 1 return owner mismatch,
    /// 2 write and set owner zero, 3 write keep owner.
    cdr_save_gate(is_current_false: bool, has_owner: bool, owner_matches: bool) {
        if owner_matches && !(!is_current_false && has_owner) { return -1; }
        if is_current_false { 0 }
        else if has_owner && !owner_matches { 1 }
        else if !has_owner { 2 } else { 3 }
    }
);
plan!(
    /// 0 set pointer, 1 pointer already session, 2 remove pointer,
    /// 3 no action.
    cdr_save_pointer(new_chat: bool, text_nonempty: bool, key_direct: bool, pointer_eq_session: bool) {
        if text_nonempty && !new_chat { return -1; }
        if key_direct && !text_nonempty { return -1; }
        if key_direct {
            if pointer_eq_session { 1 } else { 0 }
        } else if pointer_eq_session { 2 } else { 3 }
    }
);
plan!(
    /// 0 set proof, 1 set proof local, 2 remove recovery, 3 no action.
    cdr_save_recovery(has_scope: bool, text_nonempty: bool, device_local_direct: bool, recovery_exists: bool) {
        if text_nonempty && !has_scope { return -1; }
        if device_local_direct && !text_nonempty { return -1; }
        if recovery_exists && has_scope && text_nonempty { return -1; }
        if has_scope && text_nonempty {
            if device_local_direct { 1 } else { 0 }
        } else if recovery_exists { 2 } else { 3 }
    }
);
plan!(
    /// 0 throw write rejected, 1 success.
    cdr_write_commit(saved: bool, marker_saved: bool) {
        if marker_saved && !saved { return -1; }
        i64::from(saved && marker_saved)
    }
);
plan!(
    /// 0 null scope, 1 null source, 2 null guard, 3 read text/proof.
    cdr_newchat_gate(has_scope: bool, target_new_chat: bool, source_nonnull: bool, source_eq_target: bool, guard_ok: bool) {
        if target_new_chat && !has_scope { return -1; }
        if source_nonnull && !(has_scope && target_new_chat) { return -1; }
        if source_eq_target && !source_nonnull { return -1; }
        if guard_ok && !(source_nonnull && !source_eq_target) { return -1; }
        if !(has_scope && target_new_chat) { 0 }
        else if !source_nonnull || source_eq_target { 1 }
        else if !guard_ok { 2 } else { 3 }
    }
);
plan!(
    /// Phase 0 gate: 0 return, 1 clear source. Phase 1 pointer mask:
    /// 1 remove scoped, 2 remove legacy.
    cdr_drop_newchat(phase: i64, gate_flag_a: bool, gate_flag_b: bool, gate_flag_c: bool, gate_flag_d: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        if phase == 0 {
            if gate_flag_b && gate_flag_a { return -1; }
            if gate_flag_c && (gate_flag_a || gate_flag_b) { return -1; }
            if gate_flag_d && !(!gate_flag_a && !gate_flag_b && gate_flag_c) { return -1; }
            return i64::from(!gate_flag_a && !gate_flag_b && gate_flag_c && !gate_flag_d);
        }
        if gate_flag_d { return -1; }
        if gate_flag_c && !gate_flag_b { return -1; }
        i64::from(gate_flag_a) | i64::from(gate_flag_c) << 1
    }
);
plan!(
    /// 0 skip key, 1 include session. Chained collection flags.
    cdr_recovery_candidate(prefix_ok: bool, not_excluded: bool, alias_absent: bool, stamp_scope: bool, decoded_nonnull: bool, decoded_prefix_ok: bool, session_no_nul: bool) {
        let flags = [
            prefix_ok,
            not_excluded,
            alias_absent,
            stamp_scope,
            decoded_nonnull,
            decoded_prefix_ok,
            session_no_nul,
        ];
        for pair in flags.windows(2) {
            if pair[1] && !pair[0] { return -1; }
        }
        i64::from(flags.iter().all(|flag| *flag))
    }
);
plan!(
    /// 0 null gate, 1 null text, 2 null stamp, 3 return text.
    cdr_recovery_text(has_scope: bool, target_eq_source: bool, owner_matches: bool, alias_exists: bool, text_nonempty: bool, stamp_expected: bool) {
        if target_eq_source && !has_scope { return -1; }
        if owner_matches && !(has_scope && !target_eq_source) { return -1; }
        if alias_exists && !owner_matches { return -1; }
        let gate_ok = has_scope && !target_eq_source && owner_matches && !alias_exists;
        if text_nonempty && !gate_ok { return -1; }
        if stamp_expected && !text_nonempty { return -1; }
        if !gate_ok { 0 }
        else if !text_nonempty { 1 }
        else if !stamp_expected { 2 } else { 3 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lease_bind_save() {
        assert_eq!(cdr_handoff(true, true, true), 2);
        assert_eq!(cdr_migrate_owner(false, true, true, false), 2);
        assert_eq!(cdr_migrate_newchat(true, true, true, false), 1);
        assert_eq!(cdr_migrate_key(2, true, true, false, true), 1);
        assert_eq!(cdr_resolve_step(false, false), 2);
        assert_eq!(cdr_bind_gate(false, false, false, false, true), 2);
        assert_eq!(cdr_bind_publish(false, true), 1);
        assert_eq!(cdr_bind_rollback(false, true), 1);
        assert_eq!(cdr_bind_owner(false, false, true), 2);
        assert_eq!(cdr_read_route(true, true, false, true), 0);
        assert_eq!(cdr_save_gate(false, false, false), 2);
        assert_eq!(cdr_save_pointer(true, true, true, false), 0);
        assert_eq!(cdr_save_recovery(true, true, true, false), 1);
        assert_eq!(cdr_write_commit(true, false), 0);
    }

    #[test]
    fn newchat_recovery() {
        assert_eq!(cdr_newchat_gate(true, true, true, false, true), 3);
        assert_eq!(cdr_drop_newchat(0, false, false, true, false), 1);
        assert_eq!(cdr_drop_newchat(1, true, true, true, false), 3);
        assert_eq!(cdr_drop_newchat(1, false, false, true, false), -1);
        assert_eq!(
            cdr_recovery_candidate(true, true, true, true, true, true, true),
            1
        );
        assert_eq!(cdr_recovery_text(true, false, true, false, true, true), 3);
    }
}
