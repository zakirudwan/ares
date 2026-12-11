//! Remote kanban and remote bots decisions, flag/code/count only.
//! Dart keeps HTTP/RPC, JSON maps, objects, timers, sockets, all text
//! (board/bot names, ids, titles, paths, keys, messages) and the
//! originals as fallback. Trim/lowercase/regex/equality/UTF-16 length
//! are computed in Dart (Unicode exact); only flags, codes, counts and
//! indices cross. Decline -1 (or a plan starting -1) on impossible flag
//! combinations; Dart validates every code/plan range before trusting
//! it and falls back to the Dart original otherwise. Trivial format
//! (null-or, handle, member title, display path, needle, routine split
//! regex, filter match) lives in Dart pure, not here.

// ---- Remote kanban ----

/// KanbanBoardMeta.activeWorkCount.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_active_count(running: i64, ready: i64) -> i64 {
    running.wrapping_add(ready)
}

/// KanbanBoardMeta.fromJson identity source: bit0 slug trimmed empty
/// (slug falls back to the default), bit1 name trimmed empty (name
/// falls back to the resolved slug). Dart trims; decline impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_board_identity_code(slug_trimmed_empty: bool, name_trimmed_empty: bool) -> i32 {
    i32::from(slug_trimmed_empty) | (i32::from(name_trimmed_empty) << 1)
}

/// Trimmed-or-null clean gate: 1 keep trimmed, 0 null/empty.
/// `trimmed_empty` is guarded behind `has_value`; decline -1 when the
/// guarded flag is set without a value.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_clean_code(has_value: bool, trimmed_empty: bool) -> i32 {
    if !has_value {
        return if trimmed_empty { -1 } else { 0 };
    }
    i32::from(!trimmed_empty)
}

/// Trimmed non-empty list keep plan: indices whose trimmed form is
/// non-empty, in order. Dart trims and validates the indices.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_clean_list_plan(trimmed_nonempty: Vec<bool>) -> Vec<i32> {
    trimmed_nonempty
        .iter()
        .enumerate()
        .filter(|(_, keep)| **keep)
        .map(|(i, _)| i as i32)
        .collect()
}

/// KanbanTaskCard archived flag: archived == true || status archived.
/// Equality is computed in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_archived_code(archived: bool, status_is_archived: bool) -> i32 {
    i32::from(archived || status_is_archived)
}

/// KanbanBoardSnapshot extra-column plan: indices of wire columns that
/// are not workflow columns, in wire order (duplicates preserved).
/// Dart maps names to workflow codes (-1 extra, 0..=7 workflow) and
/// builds workflow-first order; decline -1 on a code outside -1..=7.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_snapshot_extra_plan(workflow_codes: Vec<i32>) -> Vec<i32> {
    if workflow_codes.iter().any(|c| !(-1..=7).contains(c)) {
        return vec![-1];
    }
    workflow_codes
        .iter()
        .enumerate()
        .filter(|(_, c)| **c == -1)
        .map(|(i, _)| i as i32)
        .collect()
}

/// KanbanBoardSnapshot.activeWorkCount: sum lengths of active
/// (running/ready, equality in Dart) columns. Plan [1, total];
/// decline [0] on ragged vectors.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_snapshot_active_plan(active: Vec<bool>, lengths: Vec<i64>) -> Vec<i64> {
    if active.len() != lengths.len() {
        return vec![0];
    }
    let total = active
        .iter()
        .zip(lengths.iter())
        .filter(|(a, _)| **a)
        .fold(0i64, |t, (_, len)| t.wrapping_add(*len));
    vec![1, total]
}

/// KanbanBoardPreferences.setBoardPinned plan: [0] unchanged,
/// [1] append slug, [2, index] remove at index. Equality/index in
/// Dart; decline [-1] on impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_pinned_plan(pinned: bool, slug_index: i64, len: i64) -> Vec<i64> {
    if len < 0 || slug_index < -1 || (slug_index >= 0 && slug_index >= len) {
        return vec![-1];
    }
    if pinned {
        if slug_index == -1 {
            vec![1]
        } else {
            vec![0]
        }
    } else if slug_index == -1 {
        vec![0]
    } else {
        vec![2, slug_index]
    }
}

/// KanbanBoardPreferences.movePinnedBoard: 1 move from->to, 0 no-op
/// (either index missing or equal). Indices from Dart equality;
/// decline -1 on out-of-range indices.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_move_pinned_code(from: i64, to: i64, len: i64) -> i32 {
    if len < 0
        || from < -1
        || to < -1
        || (from >= 0 && from >= len)
        || (to >= 0 && to >= len)
    {
        return -1;
    }
    i32::from(from >= 0 && to >= 0 && from != to)
}

/// KanbanDispatchReceipt spawned count.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_spawned_count(is_list: bool, len: i64) -> i64 {
    if is_list { len } else { 0 }
}

/// KanbanDecomposeOutcome child id keep plan: indices of non-empty
/// ids, order preserved. Dart checks emptiness and validates indices.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_child_ids_plan(nonempty: Vec<bool>) -> Vec<i32> {
    nonempty
        .iter()
        .enumerate()
        .filter(|(_, keep)| **keep)
        .map(|(i, _)| i as i32)
        .collect()
}

/// watchKanbanEvents frame gate: cursor present and events is a list.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_events_gate_code(has_cursor: bool, events_is_list: bool) -> i32 {
    i32::from(has_cursor && events_is_list)
}

// ---- Remote bots ----

/// BotRosterProfile.title source: 0 own trimmed, 1 display name,
/// 2 name. Flags guarded in Dart short-circuit order: display flags
/// only behind own empty; decline -1 impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_title_code(
    own_trimmed_nonempty: bool,
    display_nonempty: bool,
    display_ne_name: bool,
) -> i32 {
    if own_trimmed_nonempty {
        return if display_nonempty || display_ne_name {
            -1
        } else {
            0
        };
    }
    if display_ne_name && !display_nonempty {
        return -1;
    }
    if display_nonempty && display_ne_name {
        1
    } else {
        2
    }
}

/// BotRosterProfile.activity: newer of creation ms and last-active s.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_activity_value(created: Option<f64>, last_active: f64) -> f64 {
    let made = created.unwrap_or(0.0);
    if made > last_active * 1000.0 {
        made
    } else {
        last_active * 1000.0
    }
}

/// BotRosterProfile.fromJson lastActive reduce (a > b ? a : b).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_last_active(canonical: f64, last: f64) -> f64 {
    if canonical > last { canonical } else { last }
}

/// BotRosterProfile.fromJson activity session pick: 0 canonical, 1 last.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_activity_pick_code(
    has_canonical: bool,
    has_last: bool,
    canonical_active: f64,
    last_active: f64,
) -> i32 {
    if has_canonical && has_last {
        i32::from(canonical_active < last_active)
    } else {
        i32::from(!has_canonical)
    }
}

/// BotRosterProfile lookRevision: -1 no revisions map, the revision when
/// it is a non-negative int, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_look_revision(has_map: bool, revision: Option<i64>) -> i64 {
    if !has_map {
        -1
    } else {
        revision.filter(|n| *n >= 0).unwrap_or(0)
    }
}

/// botDesktopDisplayName source: 0 own trimmed, 1 display trimmed,
/// 2 Hermes (name trimmed/lowercased is default, in Dart),
/// 3 transformed name (Dart regex). Flags guarded in order;
/// decline -1 impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_desktop_name_code(
    own_trimmed_nonempty: bool,
    display_trimmed_nonempty: bool,
    name_is_default: bool,
) -> i32 {
    if own_trimmed_nonempty {
        return if display_trimmed_nonempty || name_is_default {
            -1
        } else {
            0
        };
    }
    if display_trimmed_nonempty {
        return if name_is_default { -1 } else { 1 };
    }
    if name_is_default { 2 } else { 3 }
}

/// botProfileIdentity title source: 0 typed trimmed, 1 entered
/// (non-printable/non-ASCII present, Dart regex), 2 empty.
/// `entered_nonprintable` guarded behind typed empty; decline -1.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_identity_code(typed_nonempty: bool, entered_nonprintable: bool) -> i32 {
    if typed_nonempty {
        return if entered_nonprintable { -1 } else { 0 };
    }
    if entered_nonprintable { 1 } else { 2 }
}

/// BotProfileConfigured.failed keep plan: indices not applied, in
/// applied order. Keys stay in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_failed_plan(applied: Vec<bool>) -> Vec<i32> {
    applied
        .iter()
        .enumerate()
        .filter(|(_, ok)| !**ok)
        .map(|(i, _)| i as i32)
        .collect()
}

/// BotProfileConfigured.fromJson: [confirm_required, ui_meta_conflict]
/// as 0/1 codes. The confirm message itself stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_configured_plan(
    confirm_required: bool,
    applied_is_map: bool,
    conflicts_is_map: bool,
) -> Vec<i32> {
    // conflicts_is_map is guarded behind applied_is_map in Dart.
    if conflicts_is_map && !applied_is_map {
        return vec![-1];
    }
    vec![
        i32::from(confirm_required),
        i32::from(applied_is_map && conflicts_is_map),
    ]
}

/// RoutineJob.fromJson enabled: enabled != false && state != paused.
/// Equality in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_routine_enabled_code(enabled_is_false: bool, state_is_paused: bool) -> i32 {
    i32::from(!enabled_is_false && !state_is_paused)
}

/// RoutineJob.isLegacyDelegated: prompt prefix (Dart startsWith) and
/// bot non-empty, guarded behind the prefix; decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_legacy_code(prefix_matches: bool, bot_nonempty: bool) -> i32 {
    if !prefix_matches {
        return if bot_nonempty { -1 } else { 0 };
    }
    i32::from(bot_nonempty)
}

/// RoomCapabilities maxLogLimit default.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_max_log(value: Option<i64>) -> i64 {
    value.unwrap_or(500)
}

/// RoomSendResult accepted: accepted != false.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_send_accepted_code(accepted_is_false: bool) -> i32 {
    i32::from(!accepted_is_false)
}

/// DisplayLease holder: Dart switch maps holder to 0 agent, 1 human,
/// 2 other/null. Returns 1 agent, 0 human, -1 invalid; decline -2
/// on a holder code outside 0..=2.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_lease_holder_code(holder_code: i32) -> i32 {
    match holder_code {
        0 => 1,
        1 => 0,
        2 => -1,
        _ => -2,
    }
}

/// DisplayThumbnail.decode pre-gate: 1 may decode, 0 reject. Dart
/// computes presence, data:image/ prefix and UTF-16 length; flags
/// guarded behind presence. Decline -1 impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_thumbnail_gate_code(
    has_url: bool,
    starts_data_image: bool,
    len: i64,
    max_bytes: i64,
) -> i32 {
    if max_bytes < 0 || len < -1 {
        return -1;
    }
    if !has_url {
        return if starts_data_image || len != -1 { -1 } else { 0 };
    }
    if len < 0 {
        return -1;
    }
    let limit = max_bytes / 3 * 4 + 128;
    i32::from(starts_data_image && len <= limit)
}

/// DisplayThumbnail.decode byte-length gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_thumbnail_bytes_gate(len: i64, max_bytes: i64) -> i32 {
    i32::from(len > 0 && len <= max_bytes)
}

/// Bot RPC error mapping: 0 unsupported, 1 denied, 2 unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_rpc_error_code(code: Option<i64>) -> i32 {
    match code {
        Some(-32601) => 0,
        Some(401) | Some(403) => 1,
        _ => 2,
    }
}

/// profiles.* error mapping: 0 unsupported, 1 denied, 2 refusal with
/// trimmed message (message stays Dart), 3 unavailable.
/// `message_trimmed_nonempty` guarded behind an other-int code;
/// decline -1 impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_profile_error_code(code: Option<i64>, message_trimmed_nonempty: bool) -> i32 {
    match code {
        Some(-32601) => {
            if message_trimmed_nonempty { -1 } else { 0 }
        }
        Some(401) | Some(403) => {
            if message_trimmed_nonempty { -1 } else { 1 }
        }
        Some(_) => {
            if message_trimmed_nonempty { 2 } else { 3 }
        }
        None => {
            if message_trimmed_nonempty { -1 } else { 3 }
        }
    }
}

/// botProfileCreate model/provider pair: 1 include both trimmed
/// (values stay Dart), 0 omit when either trims empty.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_create_model_code(model_trimmed_nonempty: bool, provider_trimmed_nonempty: bool) -> i32 {
    i32::from(model_trimmed_nonempty && provider_trimmed_nonempty)
}

/// botSaveLook outcome: 0 persisted, 1 failed, 2 unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_look_save_code(applied: Option<bool>) -> i32 {
    match applied {
        Some(true) => 0,
        Some(false) => 1,
        None => 2,
    }
}

/// findCanonicalChat row match: 1 title is Bot Chat (Dart trim +
/// equality) and id trims non-empty, else 0. Id flag guarded behind
/// the title match; decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_canonical_match_code(title_is_bot_chat: bool, id_trimmed_nonempty: bool) -> i32 {
    if !title_is_bot_chat {
        return if id_trimmed_nonempty { -1 } else { 0 };
    }
    i32::from(id_trimmed_nonempty)
}

/// createCanonicalChat stored/runtime plan: [valid, needs_title_write]
/// 0/1 codes; ids stay Dart. Flags guarded: stored-empty behind
/// has_stored, runtime flags behind valid stored, runtime-differs
/// behind runtime trimmed non-empty. Decline [-1] impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_canonical_stored_plan(
    has_stored: bool,
    stored_trimmed_nonempty: bool,
    runtime_trimmed_nonempty: bool,
    runtime_ne_stored: bool,
) -> Vec<i32> {
    if !has_stored {
        return if stored_trimmed_nonempty
            || runtime_trimmed_nonempty
            || runtime_ne_stored
        {
            vec![-1]
        } else {
            vec![0, 0]
        };
    }
    if !stored_trimmed_nonempty {
        return if runtime_trimmed_nonempty || runtime_ne_stored {
            vec![-1]
        } else {
            vec![0, 0]
        };
    }
    if runtime_ne_stored && !runtime_trimmed_nonempty {
        return vec![-1];
    }
    vec![1, i32::from(runtime_trimmed_nonempty && runtime_ne_stored)]
}

/// botRoutineAdd repeat gate: repeat present and positive.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_repeat_gate_code(repeat: Option<i64>) -> i32 {
    i32::from(repeat.is_some_and(|r| r > 0))
}

/// botRoutineAdd listed-job resolve: id equals reply, else name
/// equals reply (equality in Dart, name guarded behind id mismatch).
/// Decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_routine_resolve_code(id_eq: bool, name_eq: bool) -> i32 {
    if id_eq {
        return if name_eq { -1 } else { 1 };
    }
    i32::from(name_eq)
}

/// watchDisplayInstall event plan: [0] ignore, [1] log line,
/// [2, exit code] done (non-int code reads as 1, as the Dart
/// original). Dart switch maps event type to 0 log, 1 done, 2 other;
/// key equality guarded behind a non-null profile key and a known
/// event. Decline [-1] impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_install_event_plan(
    event_code: i32,
    has_profile_key: bool,
    key_eq: bool,
    code: Option<i64>,
) -> Vec<i64> {
    if !(0..=2).contains(&event_code) {
        return vec![-1];
    }
    if event_code == 2 {
        return if has_profile_key || key_eq {
            vec![-1]
        } else {
            vec![0]
        };
    }
    if key_eq && !has_profile_key {
        return vec![-1];
    }
    if has_profile_key && !key_eq {
        return vec![0];
    }
    if event_code == 0 {
        vec![1]
    } else {
        vec![2, code.unwrap_or(1)]
    }
}

/// answerDisplayInstallSudo key gate (any profile when null):
/// equality in Dart, guarded behind a non-null profile key.
/// Decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_sudo_gate_code(has_profile_key: bool, key_eq: bool) -> i32 {
    if !has_profile_key {
        return if key_eq { -1 } else { 1 };
    }
    i32::from(key_eq)
}

/// botProfileAvatarUrl gate: found, data present and decodable.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_avatar_gate_code(found: bool, has_data: bool, decode_ok: bool) -> i32 {
    i32::from(found && has_data && decode_ok)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kanban_decisions() {
        assert_eq!(rk_active_count(2, 3), 5);
        assert_eq!(rk_board_identity_code(false, false), 0);
        assert_eq!(rk_board_identity_code(true, true), 3);
        assert_eq!(rk_board_identity_code(false, true), 2);
        assert_eq!(rk_clean_code(true, false), 1);
        assert_eq!(rk_clean_code(true, true), 0);
        assert_eq!(rk_clean_code(false, false), 0);
        assert_eq!(rk_clean_code(false, true), -1);
        assert_eq!(rk_clean_list_plan(vec![true, false, true]), [0, 2]);
        assert_eq!(rk_archived_code(false, true), 1);
        assert_eq!(rk_archived_code(false, false), 0);
        assert_eq!(rk_snapshot_extra_plan(vec![-1, 3, -1]), [0, 2]);
        assert_eq!(rk_snapshot_extra_plan(vec![8]), [-1]);
        assert_eq!(rk_snapshot_extra_plan(vec![-2]), [-1]);
        assert_eq!(
            rk_snapshot_active_plan(vec![true, false, true], vec![2, 9, 3]),
            [1, 5]
        );
        assert_eq!(rk_snapshot_active_plan(vec![true], vec![]), [0]);
        assert_eq!(rk_pinned_plan(true, -1, 1), [1]);
        assert_eq!(rk_pinned_plan(true, 0, 1), [0]);
        assert_eq!(rk_pinned_plan(false, 0, 2), [2, 0]);
        assert_eq!(rk_pinned_plan(false, -1, 0), [0]);
        assert_eq!(rk_pinned_plan(true, 1, 1), [-1]);
        assert_eq!(rk_pinned_plan(true, -2, 1), [-1]);
        assert_eq!(rk_move_pinned_code(0, 2, 3), 1);
        assert_eq!(rk_move_pinned_code(0, 0, 3), 0);
        assert_eq!(rk_move_pinned_code(-1, 0, 1), 0);
        assert_eq!(rk_move_pinned_code(0, 3, 3), -1);
        assert_eq!(rk_spawned_count(true, 4), 4);
        assert_eq!(rk_spawned_count(false, 4), 0);
        assert_eq!(rk_child_ids_plan(vec![true, false, true]), [0, 2]);
        assert_eq!(rk_events_gate_code(true, true), 1);
        assert_eq!(rk_events_gate_code(false, true), 0);
    }

    #[test]
    fn bot_decisions() {
        assert_eq!(rb_title_code(true, false, false), 0);
        assert_eq!(rb_title_code(true, true, false), -1);
        assert_eq!(rb_title_code(false, true, true), 1);
        assert_eq!(rb_title_code(false, true, false), 2);
        assert_eq!(rb_title_code(false, false, true), -1);
        assert_eq!(rb_activity_value(Some(5000.0), 2.0), 5000.0);
        assert_eq!(rb_activity_value(None, 2.0), 2000.0);
        assert_eq!(rb_last_active(3.0, 5.0), 5.0);
        assert_eq!(rb_activity_pick_code(true, true, 5.0, 5.0), 0);
        assert_eq!(rb_activity_pick_code(true, true, 4.0, 5.0), 1);
        assert_eq!(rb_activity_pick_code(false, false, 0.0, 0.0), 1);
        assert_eq!(rb_look_revision(false, Some(3)), -1);
        assert_eq!(rb_look_revision(true, Some(-2)), 0);
        assert_eq!(rb_look_revision(true, Some(3)), 3);
        assert_eq!(rb_desktop_name_code(true, false, false), 0);
        assert_eq!(rb_desktop_name_code(false, true, false), 1);
        assert_eq!(rb_desktop_name_code(false, false, true), 2);
        assert_eq!(rb_desktop_name_code(false, false, false), 3);
        assert_eq!(rb_desktop_name_code(false, true, true), -1);
        assert_eq!(rb_identity_code(true, false), 0);
        assert_eq!(rb_identity_code(false, true), 1);
        assert_eq!(rb_identity_code(false, false), 2);
        assert_eq!(rb_identity_code(true, true), -1);
        assert_eq!(rb_failed_plan(vec![true, false, false]), [1, 2]);
        assert_eq!(rb_configured_plan(true, true, true), [1, 1]);
        assert_eq!(rb_configured_plan(false, false, true), [-1]);
        assert_eq!(rb_routine_enabled_code(false, true), 0);
        assert_eq!(rb_routine_enabled_code(false, false), 1);
        assert_eq!(rb_legacy_code(true, true), 1);
        assert_eq!(rb_legacy_code(false, true), -1);
        assert_eq!(rb_max_log(None), 500);
        assert_eq!(rb_send_accepted_code(false), 1);
        assert_eq!(rb_lease_holder_code(0), 1);
        assert_eq!(rb_lease_holder_code(1), 0);
        assert_eq!(rb_lease_holder_code(2), -1);
        assert_eq!(rb_lease_holder_code(3), -2);
        assert_eq!(rb_thumbnail_gate_code(true, true, 28, 1024), 1);
        assert_eq!(rb_thumbnail_gate_code(true, false, 28, 1024), 0);
        assert_eq!(rb_thumbnail_gate_code(false, false, -1, 1024), 0);
        assert_eq!(rb_thumbnail_gate_code(false, true, -1, 1024), -1);
        assert_eq!(rb_thumbnail_bytes_gate(0, 10), 0);
        assert_eq!(rb_rpc_error_code(Some(-32601)), 0);
        assert_eq!(rb_rpc_error_code(Some(403)), 1);
        assert_eq!(rb_rpc_error_code(Some(500)), 2);
        assert_eq!(rb_profile_error_code(Some(400), true), 2);
        assert_eq!(rb_profile_error_code(Some(401), false), 1);
        assert_eq!(rb_profile_error_code(Some(401), true), -1);
        assert_eq!(rb_profile_error_code(None, false), 3);
        assert_eq!(rb_create_model_code(true, true), 1);
        assert_eq!(rb_create_model_code(true, false), 0);
        assert_eq!(rb_look_save_code(Some(true)), 0);
        assert_eq!(rb_look_save_code(None), 2);
        assert_eq!(rb_canonical_match_code(true, true), 1);
        assert_eq!(rb_canonical_match_code(false, true), -1);
        assert_eq!(rb_canonical_stored_plan(true, true, true, true), [1, 1]);
        assert_eq!(rb_canonical_stored_plan(true, false, false, false), [0, 0]);
        assert_eq!(rb_canonical_stored_plan(false, true, false, false), [-1]);
        assert_eq!(rb_repeat_gate_code(Some(3)), 1);
        assert_eq!(rb_repeat_gate_code(Some(0)), 0);
        assert_eq!(rb_routine_resolve_code(false, true), 1);
        assert_eq!(rb_routine_resolve_code(true, true), -1);
        assert_eq!(rb_install_event_plan(1, true, true, None), [2, 1]);
        assert_eq!(rb_install_event_plan(0, true, false, None), [0]);
        assert_eq!(rb_install_event_plan(2, false, false, None), [0]);
        assert_eq!(rb_install_event_plan(2, true, false, None), [-1]);
        assert_eq!(rb_sudo_gate_code(false, false), 1);
        assert_eq!(rb_sudo_gate_code(true, false), 0);
        assert_eq!(rb_sudo_gate_code(false, true), -1);
        assert_eq!(rb_avatar_gate_code(true, true, false), 0);
    }
}
