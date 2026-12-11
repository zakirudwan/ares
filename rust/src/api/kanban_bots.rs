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

/// KanbanBoardMeta.fromJson identity source: code 0..3 =
/// slug_code*2+name_code; slug_code 0 default, 1 slug trimmed;
/// name_code 0 name trimmed, 1 resolved slug. Dart trims; decline
/// -1 impossible flag combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_board_identity_code(
    has_slug: bool,
    slug_trimmed_empty: bool,
    has_name: bool,
    name_trimmed_empty: bool,
) -> i32 {
    if slug_trimmed_empty && !has_slug {
        return -1;
    }
    if !has_name && name_trimmed_empty != slug_trimmed_empty {
        return -1;
    }
    let slug_code = i32::from(!slug_trimmed_empty);
    let name_code = i32::from(name_trimmed_empty);
    slug_code * 2 + name_code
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

/// KanbanBoardSnapshot column order plan: [-1..-8 workflow slots,
/// extra wire indices in order, duplicates preserved]. Dart computes
/// is_workflow per wire name and validates the plan shape.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_snapshot_order_plan(is_workflow: Vec<bool>) -> Vec<i32> {
    let mut out: Vec<i32> = (-8..=-1).collect();
    out.extend(
        is_workflow
            .iter()
            .enumerate()
            .filter(|(_, w)| !**w)
            .map(|(i, _)| i as i32),
    );
    out
}

/// KanbanBoardSnapshot.activeWorkCount: sum lengths of active
/// (running/ready, equality in Dart) columns, wrapping. Decline -1
/// on ragged vectors or a negative length.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_snapshot_active_count(is_active: Vec<bool>, lengths: Vec<i64>) -> i64 {
    if is_active.len() != lengths.len() || lengths.iter().any(|l| *l < 0) {
        return -1;
    }
    is_active
        .iter()
        .zip(lengths.iter())
        .filter(|(a, _)| **a)
        .fold(0i64, |t, (_, len)| t.wrapping_add(*len))
}

/// KanbanBoardPreferences.setBoardPinned: 0 no-op, 1 append slug,
/// 2 remove at slug_index. Equality/index in Dart; decline -1 on
/// impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_pinned_code(pinned: bool, slug_index: i64, current_len: i64) -> i32 {
    if current_len < 0 || slug_index < -1 || slug_index >= current_len {
        return -1;
    }
    if pinned {
        i32::from(slug_index == -1)
    } else if slug_index == -1 {
        0
    } else {
        2
    }
}

/// KanbanBoardPreferences.movePinnedBoard: 1 move from->to, 0 no-op
/// (either index missing or equal). Indices from Dart equality;
/// decline -1 on out-of-range indices.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_move_pinned_code(from_index: i64, to_index: i64, current_len: i64) -> i32 {
    if current_len < 0
        || from_index < -1
        || to_index < -1
        || from_index >= current_len
        || to_index >= current_len
    {
        return -1;
    }
    i32::from(from_index >= 0 && to_index >= 0 && from_index != to_index)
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
/// 2 name. Flags guarded in Dart short-circuit order; decline -1
/// impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_title_code(
    has_own: bool,
    own_trimmed_nonempty: bool,
    display_nonempty: bool,
    display_ne_name: bool,
) -> i32 {
    if own_trimmed_nonempty && !has_own {
        return -1;
    }
    if display_ne_name && !display_nonempty {
        return -1;
    }
    if own_trimmed_nonempty {
        0
    } else if display_nonempty && display_ne_name {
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
    has_own: bool,
    own_trimmed_nonempty: bool,
    display_trimmed_nonempty: bool,
    name_is_default: bool,
) -> i32 {
    if own_trimmed_nonempty && !has_own {
        return -1;
    }
    if display_trimmed_nonempty && own_trimmed_nonempty {
        return -1;
    }
    if name_is_default && (own_trimmed_nonempty || display_trimmed_nonempty) {
        return -1;
    }
    if own_trimmed_nonempty {
        0
    } else if display_trimmed_nonempty {
        1
    } else if name_is_default {
        2
    } else {
        3
    }
}

/// filterBotRoster row match: Dart computes per-text lowercase
/// contains; 1 any match, 0 none (empty vec is 0).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_filter_match_code(matches: Vec<bool>) -> i32 {
    i32::from(matches.iter().any(|m| *m))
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

/// BotProfileConfigured.fromJson: code 0..3 =
/// confirm_required*2 + ui_meta_conflict. The confirm message
/// itself stays in Dart. Decline -1 impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_configured_code(
    confirm_required: bool,
    applied_is_map: bool,
    conflicts_is_map: bool,
) -> i32 {
    if conflicts_is_map && !applied_is_map {
        return -1;
    }
    i32::from(confirm_required) * 2 + i32::from(applied_is_map && conflicts_is_map)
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

/// DisplayLease holder: 1 agent, 0 human, 2 invalid (equality in
/// Dart). Decline -1 when both flags are set.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_lease_holder_code(is_agent: bool, is_human: bool) -> i32 {
    if is_agent && is_human {
        return -1;
    }
    if is_agent {
        1
    } else if is_human {
        0
    } else {
        2
    }
}

/// DisplayThumbnail.decode pre-gate: 1 may decode, 0 reject. Dart
/// computes presence, data:image/ prefix and UTF-16 length; flags
/// guarded behind presence. Decline -1 impossible combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_thumbnail_gate_code(
    has_data_url: bool,
    starts_with_data_image: bool,
    len_utf16: i64,
    max_bytes: i64,
) -> i32 {
    if max_bytes < 0 || len_utf16 < 0 {
        return -1;
    }
    if !has_data_url {
        return if starts_with_data_image || len_utf16 != 0 {
            -1
        } else {
            0
        };
    }
    if starts_with_data_image && len_utf16 < 11 {
        return -1;
    }
    let limit = (max_bytes / 3).wrapping_mul(4).wrapping_add(128);
    i32::from(starts_with_data_image && len_utf16 <= limit)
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

/// createCanonicalChat stored/runtime: 0 invalid, 1 valid without
/// title write, 2 valid with title write to the raw runtime id.
/// Ids stay Dart; flags guarded in order. Decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_canonical_stored_code(
    has_stored: bool,
    stored_trimmed_empty: bool,
    runtime_trimmed_nonempty: bool,
    runtime_ne_stored: bool,
) -> i32 {
    if stored_trimmed_empty && !has_stored {
        return -1;
    }
    let valid = has_stored && !stored_trimmed_empty;
    if !valid {
        return if runtime_trimmed_nonempty || runtime_ne_stored {
            -1
        } else {
            0
        };
    }
    if runtime_ne_stored && !runtime_trimmed_nonempty {
        return -1;
    }
    if runtime_trimmed_nonempty && runtime_ne_stored {
        2
    } else {
        1
    }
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

/// watchDisplayInstall event: Dart switch maps event type to
/// 0 other, 1 log, 2 done. Returns 0 ignore, 1 log line, 2 done
/// (exit code stays Dart). Key equality guarded behind a non-null
/// profile key and a known event. Decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_install_event_code(event_kind: i32, has_profile_key: bool, keys_equal: bool) -> i32 {
    if !(0..=2).contains(&event_kind) {
        return -1;
    }
    if keys_equal && (!has_profile_key || event_kind == 0) {
        return -1;
    }
    if event_kind == 0 || (has_profile_key && !keys_equal) {
        return 0;
    }
    event_kind
}

/// answerDisplayInstallSudo key gate (any profile when null):
/// equality in Dart, guarded behind a non-null profile key.
/// Decline -1 impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_sudo_gate_code(has_profile_key: bool, keys_equal: bool) -> i32 {
    if !has_profile_key {
        return if keys_equal { -1 } else { 1 };
    }
    i32::from(keys_equal)
}

/// botProfileAvatarUrl gate: found, data present and decodable.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_avatar_gate_code(found: bool, has_data: bool, decode_ok: bool) -> i32 {
    i32::from(found && has_data && decode_ok)
}

// ---- rk2_: remote_kanban.dart (part) stateful plans ----
// Flag/code/count only; cast throws stay Dart (is-check flags first).
macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}
plan!(
    /// 0 skip counts entry, 1 keep (string key, num value).
    rk2_counts_entry(counts_is_map: bool, key_is_string: bool, value_is_num: bool) {
        if (key_is_string || value_is_num) && !counts_is_map { return -1; }
        i64::from(counts_is_map && key_is_string && value_is_num)
    }
);
plan!(
    /// Mask bit0 keep column row, bit1 extra (non-workflow) column,
    /// bit2 tasks list present. Guarded flags.
    rk2_snapshot_column_row(columns_is_list: bool, entry_is_map: bool, name_is_string: bool, is_workflow: bool, tasks_is_list: bool) {
        if (entry_is_map || name_is_string || is_workflow || tasks_is_list) && !columns_is_list { return -1; }
        if (name_is_string || is_workflow || tasks_is_list) && !entry_is_map { return -1; }
        if (is_workflow || tasks_is_list) && !name_is_string { return -1; }
        let keep = columns_is_list && entry_is_map && name_is_string;
        i64::from(keep) | (i64::from(keep && !is_workflow) << 1) | (i64::from(keep && tasks_is_list) << 2)
    }
);
plan!(
    /// 0 fail invalid (task not a map), else mask bit0 parents list,
    /// bit1 children list; broken links read as empty, never fail.
    rk2_detail_gate(task_is_map: bool, links_is_map: bool, parents_is_list: bool, children_is_list: bool) {
        if (parents_is_list || children_is_list) && !links_is_map { return -1; }
        if !task_is_map { return 0; }
        1 | (i64::from(links_is_map && parents_is_list) << 1)
            | (i64::from(links_is_map && children_is_list) << 2)
    }
);
plan!(
    /// 0 skip linked task, 1 keep (map with non-empty id).
    rk2_linked_keep(list_is_list: bool, item_is_map: bool, id_nonempty: bool) {
        if (item_is_map || id_nonempty) && !list_is_list { return -1; }
        if id_nonempty && !item_is_map { return -1; }
        i64::from(list_is_list && item_is_map && id_nonempty)
    }
);
plan!(
    /// Detail list kind 0 comments, 1 runs, 2 events, 3 attachments,
    /// 4 diagnostics; decline outside. Mask bit0 list present, bit1
    /// item kept (map). Guarded item flag.
    rk2_detail_list_mask(kind: i64, list_is_list: bool, item_is_map: bool) {
        if !(0..=4).contains(&kind) { return -1; }
        if item_is_map && !list_is_list { return -1; }
        i64::from(list_is_list) | (i64::from(list_is_list && item_is_map) << 1)
    }
);
plan!(
    /// Record defaults, kind 0 comment, 1 run, 2 event, 3 linked,
    /// 4 attachment, 5 diagnostic, 6 worker log, 7 profile; decline
    /// outside. Flags a/b: primary/secondary field present (non-null
    /// toString source, or string for cast fields). Mask bit0 use
    /// primary default, bit1 use secondary default.
    rk2_record_defaults(kind: i64, a_present: bool, b_present: bool) {
        if !(0..=7).contains(&kind) { return -1; }
        // Kinds with a single defaulted field never set b.
        if matches!(kind, 0 | 6) && b_present { return -1; }
        i64::from(!a_present) | (i64::from(!b_present && !matches!(kind, 0 | 6)) << 1)
    }
);
plan!(
    /// 0 default scope segment, 1 trimmed profile segment.
    rk2_prefs_scope_pick(has_profile: bool, trim_empty: bool) {
        if trim_empty && !has_profile { return -1; }
        i64::from(has_profile && !trim_empty)
    }
);
plan!(
    /// Phase 0 raw gate: 0 empty map, 1 decode. Phase 1 entry gate:
    /// 0 skip, 1 keep (string key, bool value). Phase 2 decode result:
    /// 0 empty map (not a map / threw), 1 entries.
    rk2_collapsed_parse(phase: i64, raw_present: bool, raw_empty: bool, decoded_is_map: bool, key_is_string: bool, value_is_bool: bool) {
        match phase {
            0 => {
                if decoded_is_map || key_is_string || value_is_bool { return -1; }
                if raw_empty && !raw_present { return -1; }
                i64::from(raw_present && !raw_empty)
            }
            1 => {
                if raw_present || raw_empty || decoded_is_map { return -1; }
                i64::from(key_is_string && value_is_bool)
            }
            2 => {
                if raw_present || raw_empty || key_is_string || value_is_bool { return -1; }
                i64::from(decoded_is_map)
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 remove lane, 1 set lane collapsed value.
    rk2_lane_collapsed(collapsed_null: bool) { i64::from(!collapsed_null) }
);
plan!(
    /// 0 fail invalid (boards not a list), 1 boards; per item mask
    /// bit1 keep map item. Phase 0 list gate, phase 1 item gate.
    rk2_boards_list(phase: i64, list_is_list: bool, item_is_map: bool) {
        match phase {
            0 => {
                if item_is_map { return -1; }
                i64::from(list_is_list)
            }
            1 => {
                if list_is_list { return -1; }
                i64::from(item_is_map) << 1
            }
            _ => -1,
        }
    }
);
plan!(
    /// Unwrap kind 0 board, 1 task, 2 attachment; decline outside.
    /// 0 use raw map, 1 use nested map.
    rk2_board_unwrap(kind: i64, nested_is_map: bool) {
        if !(0..=2).contains(&kind) { return -1; }
        i64::from(nested_is_map)
    }
);
plan!(
    /// 0 fail invalid, 1 export ok (archive string non-empty).
    rk2_export_gate(archive_is_string: bool, archive_empty: bool) {
        if archive_empty && !archive_is_string { return -1; }
        i64::from(archive_is_string && !archive_empty)
    }
);
plan!(
    /// 0 fail invalid, 1 import ok (board string non-empty).
    rk2_import_gate(board_is_string: bool, board_empty: bool) {
        if board_empty && !board_is_string { return -1; }
        i64::from(board_is_string && !board_empty)
    }
);
plan!(
    /// Kind 0 profiles (not a list fails), 1 projects (not a list is
    /// empty), 2 bulk results (not a list is empty); decline outside.
    /// 0 fail invalid, 1 empty list, 2 rows.
    rk2_list_or_empty(kind: i64, list_is_list: bool) {
        if !(0..=2).contains(&kind) { return -1; }
        if list_is_list { 2 } else if kind == 0 { 0 } else { 1 }
    }
);
plan!(
    /// 0 skip bulk result row, 1 keep (map with string id).
    rk2_bulk_results(results_is_list: bool, item_is_map: bool, id_is_string: bool) {
        if (item_is_map || id_is_string) && !results_is_list { return -1; }
        if id_is_string && !item_is_map { return -1; }
        i64::from(results_is_list && item_is_map && id_is_string)
    }
);
plan!(
    /// 0 no dispatch nudge, 1 nudge. Decompose nudges only on ok;
    /// other mutations nudge after success (ok true at the call site).
    rk2_nudge_gate(is_decompose: bool, ok: bool) {
        i64::from(!is_decompose || ok)
    }
);
plan!(
    /// Phase 0 pre-open (0 return null, 1 open socket), phase 1
    /// socket refused (0 return null). Declines other phases and a
    /// refused socket that was never attempted.
    rk2_watch_entry(phase: i64, is_current: bool, socket_opened: bool) {
        match phase {
            0 => {
                if socket_opened { return -1; }
                i64::from(is_current)
            }
            1 => {
                if socket_opened { return -1; }
                0
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 ignore frame, 1 close socket (not current), 2 deliver frame.
    /// Guarded flags in HEAD order.
    rk2_watch_frame(is_current: bool, data_is_string: bool, decoded_is_map: bool, gate_ok: bool) {
        if (data_is_string || decoded_is_map || gate_ok) && !is_current { return -1; }
        if (decoded_is_map || gate_ok) && !data_is_string { return -1; }
        if gate_ok && !decoded_is_map { return -1; }
        if !is_current { 1 } else if data_is_string && decoded_is_map && gate_ok { 2 } else { 0 }
    }
);
plan!(
    /// 0 null archive path, 1 read new_path (cast stays Dart).
    rk2_archive_result(result_is_map: bool) { i64::from(result_is_map) }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kanban_decisions() {
        assert_eq!(rk_active_count(2, 3), 5);
        assert_eq!(rk_board_identity_code(true, false, true, false), 2);
        assert_eq!(rk_board_identity_code(false, false, false, false), 2);
        assert_eq!(rk_board_identity_code(true, true, true, true), 1);
        assert_eq!(rk_board_identity_code(false, true, false, false), -1);
        assert_eq!(rk_board_identity_code(true, false, false, true), -1);
        assert_eq!(rk_clean_code(true, false), 1);
        assert_eq!(rk_clean_code(true, true), 0);
        assert_eq!(rk_clean_code(false, false), 0);
        assert_eq!(rk_clean_code(false, true), -1);
        assert_eq!(rk_clean_list_plan(vec![true, false, true]), [0, 2]);
        assert_eq!(rk_archived_code(false, true), 1);
        assert_eq!(rk_archived_code(false, false), 0);
        assert_eq!(
            rk_snapshot_order_plan(vec![false, true, false]),
            [-8, -7, -6, -5, -4, -3, -2, -1, 0, 2]
        );
        assert_eq!(
            rk_snapshot_active_count(vec![true, false, true], vec![2, 9, 3]),
            5
        );
        assert_eq!(rk_snapshot_active_count(vec![true], vec![]), -1);
        assert_eq!(rk_snapshot_active_count(vec![true], vec![-1]), -1);
        assert_eq!(rk_pinned_code(true, -1, 1), 1);
        assert_eq!(rk_pinned_code(true, 0, 1), 0);
        assert_eq!(rk_pinned_code(false, 0, 2), 2);
        assert_eq!(rk_pinned_code(false, -1, 0), 0);
        assert_eq!(rk_pinned_code(true, 1, 1), -1);
        assert_eq!(rk_pinned_code(true, -2, 1), -1);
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
        assert_eq!(rb_title_code(true, true, false, false), 0);
        assert_eq!(rb_title_code(false, true, false, false), -1);
        assert_eq!(rb_title_code(false, false, true, true), 1);
        assert_eq!(rb_title_code(true, false, true, false), 2);
        assert_eq!(rb_title_code(false, false, false, true), -1);
        assert_eq!(rb_activity_value(Some(5000.0), 2.0), 5000.0);
        assert_eq!(rb_activity_value(None, 2.0), 2000.0);
        assert_eq!(rb_last_active(3.0, 5.0), 5.0);
        assert_eq!(rb_activity_pick_code(true, true, 5.0, 5.0), 0);
        assert_eq!(rb_activity_pick_code(true, true, 4.0, 5.0), 1);
        assert_eq!(rb_activity_pick_code(false, false, 0.0, 0.0), 1);
        assert_eq!(rb_look_revision(false, Some(3)), -1);
        assert_eq!(rb_look_revision(true, Some(-2)), 0);
        assert_eq!(rb_look_revision(true, Some(3)), 3);
        assert_eq!(rb_desktop_name_code(true, true, false, false), 0);
        assert_eq!(rb_desktop_name_code(false, false, true, false), 1);
        assert_eq!(rb_desktop_name_code(false, false, false, true), 2);
        assert_eq!(rb_desktop_name_code(false, false, false, false), 3);
        assert_eq!(rb_desktop_name_code(false, false, true, true), -1);
        assert_eq!(rb_filter_match_code(vec![false, true]), 1);
        assert_eq!(rb_filter_match_code(vec![]), 0);
        assert_eq!(rb_identity_code(true, false), 0);
        assert_eq!(rb_identity_code(false, true), 1);
        assert_eq!(rb_identity_code(false, false), 2);
        assert_eq!(rb_identity_code(true, true), -1);
        assert_eq!(rb_failed_plan(vec![true, false, false]), [1, 2]);
        assert_eq!(rb_configured_code(true, true, true), 3);
        assert_eq!(rb_configured_code(false, false, true), -1);
        assert_eq!(rb_routine_enabled_code(false, true), 0);
        assert_eq!(rb_routine_enabled_code(false, false), 1);
        assert_eq!(rb_legacy_code(true, true), 1);
        assert_eq!(rb_legacy_code(false, true), -1);
        assert_eq!(rb_max_log(None), 500);
        assert_eq!(rb_send_accepted_code(false), 1);
        assert_eq!(rb_lease_holder_code(true, false), 1);
        assert_eq!(rb_lease_holder_code(false, true), 0);
        assert_eq!(rb_lease_holder_code(false, false), 2);
        assert_eq!(rb_lease_holder_code(true, true), -1);
        assert_eq!(rb_thumbnail_gate_code(true, true, 28, 1024), 1);
        assert_eq!(rb_thumbnail_gate_code(true, false, 28, 1024), 0);
        assert_eq!(rb_thumbnail_gate_code(false, false, 0, 1024), 0);
        assert_eq!(rb_thumbnail_gate_code(false, true, 0, 1024), -1);
        assert_eq!(rb_thumbnail_gate_code(true, true, 5, 1024), -1);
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
        assert_eq!(rb_canonical_stored_code(true, false, true, true), 2);
        assert_eq!(rb_canonical_stored_code(true, true, false, false), 0);
        assert_eq!(rb_canonical_stored_code(false, true, false, false), -1);
        assert_eq!(rb_repeat_gate_code(Some(3)), 1);
        assert_eq!(rb_repeat_gate_code(Some(0)), 0);
        assert_eq!(rb_routine_resolve_code(false, true), 1);
        assert_eq!(rb_routine_resolve_code(true, true), -1);
        assert_eq!(rb_install_event_code(2, true, true), 2);
        assert_eq!(rb_install_event_code(1, true, false), 0);
        assert_eq!(rb_install_event_code(0, false, false), 0);
        assert_eq!(rb_install_event_code(0, true, true), -1);
        assert_eq!(rb_install_event_code(3, false, false), -1);
        assert_eq!(rb_sudo_gate_code(false, false), 1);
        assert_eq!(rb_sudo_gate_code(true, false), 0);
        assert_eq!(rb_sudo_gate_code(false, true), -1);
        assert_eq!(rb_avatar_gate_code(true, true, false), 0);
    }
}
#[cfg(test)]
mod tests_rk2 {
    use super::*;
    fn b(m: u32, i: u32) -> bool { m >> i & 1 == 1 }
    #[test]
    fn rk2_truth_tables() {
        for m in 0..32u32 {
            let v: Vec<bool> = (0..5).map(|i| b(m, i)).collect();
            assert_eq!(rk2_counts_entry(v[0], v[1], v[2]),
                if (v[1] || v[2]) && !v[0] { -1 } else { i64::from(v[0] && v[1] && v[2]) });
            let keep = v[0] && v[1] && v[2];
            assert_eq!(rk2_snapshot_column_row(v[0], v[1], v[2], v[3], v[4]),
                if ((v[1] || v[2] || v[3] || v[4]) && !v[0])
                    || ((v[2] || v[3] || v[4]) && !v[1])
                    || ((v[3] || v[4]) && !v[2]) { -1 }
                else { i64::from(keep) | (i64::from(keep && !v[3]) << 1) | (i64::from(keep && v[4]) << 2) }, "{m}");
            assert_eq!(rk2_detail_gate(v[0], v[1], v[2], v[3]),
                if (v[2] || v[3]) && !v[1] { -1 } else if !v[0] { 0 }
                else { 1 | (i64::from(v[1] && v[2]) << 1) | (i64::from(v[1] && v[3]) << 2) });
            assert_eq!(rk2_watch_frame(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && !v[0]) || ((v[2] || v[3]) && !v[1]) || (v[3] && !v[2]) { -1 }
                else if !v[0] { 1 } else if v[1] && v[2] && v[3] { 2 } else { 0 });
        }
        for m in 0..8u32 {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            assert_eq!(rk2_linked_keep(v[0], v[1], v[2]),
                if ((v[1] || v[2]) && !v[0]) || (v[2] && !v[1]) { -1 }
                else { i64::from(v[0] && v[1] && v[2]) });
            assert_eq!(rk2_bulk_results(v[0], v[1], v[2]),
                if ((v[1] || v[2]) && !v[0]) || (v[2] && !v[1]) { -1 }
                else { i64::from(v[0] && v[1] && v[2]) });
        }
        for kind in -1..9i64 { for m in 0..4u32 {
            let (a, c) = (b(m, 0), b(m, 1));
            assert_eq!(rk2_record_defaults(kind, a, c),
                if !(0..=7).contains(&kind) || (matches!(kind, 0 | 6) && c) { -1 }
                else { i64::from(!a) | (i64::from(!c && !matches!(kind, 0 | 6)) << 1) });
            assert_eq!(rk2_detail_list_mask(kind, a, c),
                if !(0..=4).contains(&kind) || (c && !a) { -1 }
                else { i64::from(a) | (i64::from(a && c) << 1) });
            assert_eq!(rk2_board_unwrap(kind, a),
                if !(0..=2).contains(&kind) { -1 } else { i64::from(a) });
            assert_eq!(rk2_list_or_empty(kind, a),
                if !(0..=2).contains(&kind) { -1 } else if a { 2 } else if kind == 0 { 0 } else { 1 });
        } }
        for m in 0..4u32 {
            let (a, c) = (b(m, 0), b(m, 1));
            assert_eq!(rk2_prefs_scope_pick(a, c), if c && !a { -1 } else { i64::from(a && !c) });
            assert_eq!(rk2_export_gate(a, c), if c && !a { -1 } else { i64::from(a && !c) });
            assert_eq!(rk2_import_gate(a, c), if c && !a { -1 } else { i64::from(a && !c) });
            assert_eq!(rk2_nudge_gate(a, c), i64::from(!a || c));
            assert_eq!(rk2_watch_entry(0, a, false), i64::from(a));
            assert_eq!(rk2_watch_entry(1, a, false), 0);
            assert_eq!(rk2_watch_entry(2, a, c), -1);
            assert_eq!(rk2_boards_list(0, a, false), i64::from(a));
            assert_eq!(rk2_boards_list(1, false, a), i64::from(a) << 1);
        }
        assert_eq!(rk2_lane_collapsed(true), 0);
        assert_eq!(rk2_lane_collapsed(false), 1);
        assert_eq!(rk2_archive_result(true), 1);
        assert_eq!(rk2_collapsed_parse(0, true, false, false, false, false), 1);
        assert_eq!(rk2_collapsed_parse(0, false, false, false, false, false), 0);
        assert_eq!(rk2_collapsed_parse(1, false, false, false, true, true), 1);
        assert_eq!(rk2_collapsed_parse(2, false, false, false, false, false), 0);
        assert_eq!(rk2_collapsed_parse(3, false, false, false, false, false), -1);
    }
}

// ---- rb2 batch (331): flag/code/count only, decline -1 via Dart validation ----
/// Dart gate `RosterNameInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_roster_name_invalid(is_string: bool, nonempty: bool) -> i32 {
    if !is_string || !nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `SlugFits`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_slug_fits(slug_length: i64, limit: i64) -> i32 {
    if slug_length <= limit {
        1
    } else {
        0
    }
}
/// Dart gate `ProfilesListInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_profiles_list_invalid(is_list: bool, count: i64) -> i32 {
    if count < 0 {
        return -1;
    }
    if !is_list {
        1
    } else {
        0
    }
}
/// Dart gate `ProfileRowInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_profile_row_invalid(is_map: bool, is_list: bool) -> i32 {
    if is_map && is_list {
        return -1;
    }
    if !is_map {
        1
    } else {
        0
    }
}
/// Dart gate `RoutineNameInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_routine_name_invalid(is_string: bool, nonempty: bool) -> i32 {
    if !is_string || !nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `RoutineProfileInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_routine_profile_invalid(is_string: bool, nonempty: bool) -> i32 {
    if !is_string || !nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `RawStringGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_raw_string_gate(is_string: bool, nonempty: bool) -> i32 {
    if is_string && nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `ProtocolVersionInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_protocol_version_invalid(is_int: bool, is_num: bool) -> i32 {
    if is_int && !is_num {
        return -1;
    }
    if !is_int {
        1
    } else {
        0
    }
}
/// Dart gate `RoomIdInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_room_id_invalid(is_string: bool, nonempty: bool) -> i32 {
    if !is_string || !nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `RoomInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_room_invalid(is_map: bool, is_list: bool) -> i32 {
    if is_map && is_list {
        return -1;
    }
    if !is_map {
        1
    } else {
        0
    }
}
/// Dart gate `EventsListInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_events_list_invalid(is_list: bool, count: i64) -> i32 {
    if count < 0 {
        return -1;
    }
    if !is_list {
        1
    } else {
        0
    }
}
/// Dart gate `MimeImageGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_mime_image_gate(is_image: bool, mime_nonempty: bool) -> i32 {
    if is_image && !mime_nonempty {
        return -1;
    }
    if !is_image {
        1
    } else {
        0
    }
}
/// Dart gate `SessionsListInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_sessions_list_invalid(is_list: bool, count: i64) -> i32 {
    if count < 0 {
        return -1;
    }
    if !is_list {
        1
    } else {
        0
    }
}
/// Dart gate `JobsListInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_jobs_list_invalid(is_list: bool, count: i64) -> i32 {
    if count < 0 {
        return -1;
    }
    if !is_list {
        1
    } else {
        0
    }
}
/// Dart gate `LegacyJobKeep`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_legacy_job_keep(legacy_delegated: bool, enabled: bool) -> i32 {
    if legacy_delegated && enabled {
        1
    } else {
        0
    }
}
/// Dart gate `PausedIdsGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_paused_ids_gate(paused_count: i64, raw_present: bool) -> i32 {
    if paused_count < 0 || !raw_present {
        return -1;
    }
    if paused_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `RoomsListInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_rooms_list_invalid(is_list: bool, count: i64) -> i32 {
    if count < 0 {
        return -1;
    }
    if !is_list {
        1
    } else {
        0
    }
}
/// Dart gate `LeaseInvalid`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_lease_invalid(is_map: bool, is_list: bool) -> i32 {
    if is_map && is_list {
        return -1;
    }
    if !is_map {
        1
    } else {
        0
    }
}
/// Dart gate `JobIdGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_job_id_gate(is_string: bool, nonempty: bool) -> i32 {
    if is_string && nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `ProfileKeyDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb2_profile_key_drop(key_present: bool, key_same: bool) -> i32 {
    if key_present && !key_same {
        1
    } else {
        0
    }
}
#[cfg(test)]
mod rb2_batch_tests {
    use super::*;
    #[test]
    fn rb2_gates_match_dart_truth_tables() {
        assert_eq!(rb2_roster_name_invalid(false, false), 1);
        assert_eq!(rb2_roster_name_invalid(false, true), 1);
        assert_eq!(rb2_roster_name_invalid(true, false), 1);
        assert_eq!(rb2_roster_name_invalid(true, true), 0);
        assert_eq!(rb2_profile_row_invalid(false, false), 1);
        assert_eq!(rb2_profile_row_invalid(false, true), 1);
        assert_eq!(rb2_profile_row_invalid(true, false), 0);
        assert_eq!(rb2_profile_row_invalid(true, true), -1);
        assert_eq!(rb2_routine_name_invalid(false, false), 1);
        assert_eq!(rb2_routine_name_invalid(false, true), 1);
        assert_eq!(rb2_routine_name_invalid(true, false), 1);
        assert_eq!(rb2_routine_name_invalid(true, true), 0);
        assert_eq!(rb2_routine_profile_invalid(false, false), 1);
        assert_eq!(rb2_routine_profile_invalid(false, true), 1);
        assert_eq!(rb2_routine_profile_invalid(true, false), 1);
        assert_eq!(rb2_routine_profile_invalid(true, true), 0);
        assert_eq!(rb2_raw_string_gate(false, false), 0);
        assert_eq!(rb2_raw_string_gate(false, true), 0);
        assert_eq!(rb2_raw_string_gate(true, false), 0);
        assert_eq!(rb2_raw_string_gate(true, true), 1);
        assert_eq!(rb2_protocol_version_invalid(false, false), 1);
        assert_eq!(rb2_protocol_version_invalid(false, true), 1);
        assert_eq!(rb2_protocol_version_invalid(true, false), -1);
        assert_eq!(rb2_protocol_version_invalid(true, true), 0);
        assert_eq!(rb2_room_id_invalid(false, false), 1);
        assert_eq!(rb2_room_id_invalid(false, true), 1);
        assert_eq!(rb2_room_id_invalid(true, false), 1);
        assert_eq!(rb2_room_id_invalid(true, true), 0);
        assert_eq!(rb2_room_invalid(false, false), 1);
        assert_eq!(rb2_room_invalid(false, true), 1);
        assert_eq!(rb2_room_invalid(true, false), 0);
        assert_eq!(rb2_room_invalid(true, true), -1);
        assert_eq!(rb2_mime_image_gate(false, false), 1);
        assert_eq!(rb2_mime_image_gate(false, true), 1);
        assert_eq!(rb2_mime_image_gate(true, false), -1);
        assert_eq!(rb2_mime_image_gate(true, true), 0);
        assert_eq!(rb2_legacy_job_keep(false, false), 0);
        assert_eq!(rb2_legacy_job_keep(false, true), 0);
        assert_eq!(rb2_legacy_job_keep(true, false), 0);
        assert_eq!(rb2_legacy_job_keep(true, true), 1);
        assert_eq!(rb2_lease_invalid(false, false), 1);
        assert_eq!(rb2_lease_invalid(false, true), 1);
        assert_eq!(rb2_lease_invalid(true, false), 0);
        assert_eq!(rb2_lease_invalid(true, true), -1);
        assert_eq!(rb2_job_id_gate(false, false), 0);
        assert_eq!(rb2_job_id_gate(false, true), 0);
        assert_eq!(rb2_job_id_gate(true, false), 0);
        assert_eq!(rb2_job_id_gate(true, true), 1);
        assert_eq!(rb2_profile_key_drop(false, false), 0);
        assert_eq!(rb2_profile_key_drop(false, true), 0);
        assert_eq!(rb2_profile_key_drop(true, false), 1);
        assert_eq!(rb2_profile_key_drop(true, true), 0);
    }
}
