//! Stateful decision plans for `projects_repository.dart`.
//! Flag/code/count only: project ids, names, folder paths and cache text
//! never cross; Dart computes equality/contains/prefix flags with guarded
//! short-circuit and executes every side effect. -1 declines to Dart.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// Refresh completion: 0 return current (closed/superseded/revision
    /// moved), 1 apply result.
    pr_refresh_apply(closed: bool, generation_eq: bool, revision_eq: bool) {
        i64::from(!closed && generation_eq && revision_eq)
    }
);
plan!(
    /// Refresh failure fallback bits: 1 use request-start (else cache),
    /// 2 keep current support (else fallback support).
    pr_refresh_fallback(support_unknown: bool, is_empty: bool, has_active: bool, current_support_unknown: bool) {
        i64::from(!support_unknown || !is_empty || has_active)
            | i64::from(!current_support_unknown) << 1
    }
);
plan!(
    /// Overview entry: 0 throw closed, 1 throw unsupported, 2 return
    /// cache, 3 fetch.
    pr_overview_gate(closed: bool, support_unsupported: bool, overview_unsupported: bool, refresh: bool, has_cache: bool) {
        if closed { 0 }
        else if support_unsupported || overview_unsupported { 1 }
        else if !refresh && has_cache { 2 } else { 3 }
    }
);
plan!(
    /// Overview success: 0 throw closed, 1 store and return, 2 return
    /// newer, 3 recurse with refresh, 4 throw superseded.
    pr_overview_apply(closed: bool, generation_eq: bool, has_newer: bool, placement_eq: bool) {
        if closed { 0 }
        else if generation_eq { 1 }
        else if has_newer { 2 }
        else if !placement_eq { 3 } else { 4 }
    }
);
plan!(
    /// Overview unsupported catch bits: 1 mark unsupported and clear cache
    /// (only when open and current generation), 2 return newer instead of
    /// rethrowing.
    pr_overview_unsupported(closed: bool, generation_eq: bool, has_newer: bool) {
        i64::from(!closed && generation_eq) | i64::from(has_newer) << 1
    }
);
plan!(
    /// Overview generic catch: 0 rethrow, 1 return newer.
    pr_overview_catch(has_newer: bool) { i64::from(has_newer) }
);
plan!(
    /// Newer overview availability: 0 null, 1 cached newer overview.
    pr_newer_overview(closed: bool, cache_generation: i64, generation: i64, has_cache: bool) {
        if cache_generation < 0 || generation < 0 { return -1; }
        i64::from(!closed && cache_generation > generation && has_cache)
    }
);
plan!(
    /// Adopt path validation (path text stays Dart): 0 ok, 1 throw
    /// required, 2 throw absolute required.
    pr_adopt_path_code(trimmed_empty: bool, starts_slash: bool) {
        if starts_slash && trimmed_empty { return -1; }
        if trimmed_empty { 1 } else if !starts_slash { 2 } else { 0 }
    }
);
plan!(
    /// Create dispatch: 0 direct, 1 serialized mutation.
    pr_create_plan(select: bool) { i64::from(select) }
);
plan!(
    /// Folder binding after create: 0 none, 1 adopt add-folder attempt,
    /// 2 provision then bind attempt.
    pr_create_folder(has_adopt_path: bool, working_dir_null: bool, folders_empty: bool, has_provisioner: bool) {
        if has_adopt_path {
            if working_dir_null { 1 } else { 0 }
        } else if folders_empty && has_provisioner { 2 } else { 0 }
    }
);
plan!(
    /// Folderless adoption verdict: 0 return created, 1 throw adoption
    /// exception after emitting.
    pr_create_folderless(has_adopt_path: bool, working_dir_null: bool) {
        // The Dart callsite only runs under adoptPath != null and its
        // fallback ignores has_adopt_path (working_dir_null alone -> 1),
        // so decline the unreachable combo instead of disagreeing (0).
        if !has_adopt_path && working_dir_null { return -1; }
        i64::from(has_adopt_path && working_dir_null)
    }
);
plan!(
    /// One reconcile row in create: 0 skip placeholder, 1 add created and
    /// mark present, 2 keep project. Placeholder wins over created id.
    pr_create_row(is_placeholder: bool, is_created: bool) {
        if is_placeholder { 0 } else if is_created { 1 } else { 2 }
    }
);
plan!(
    /// Mutation catch: 0 rethrow (optimistic marker already cleared),
    /// 1 roll back.
    pr_rollback_gate(has_optimistic: bool) { i64::from(has_optimistic) }
);
plan!(
    /// Rename rollback emit: 0 keep latest, 1 restore original.
    pr_rename_rollback(has_original: bool, name_eq: bool) {
        if name_eq && !has_original { return -1; }
        i64::from(has_original && name_eq)
    }
);
plan!(
    /// Set-active rollback emit: 0 keep latest, 1 restore previous active.
    pr_set_active_rollback(latest_active_eq: bool) { i64::from(latest_active_eq) }
);
plan!(
    /// Move session: 0 return un-file reason, 1 return no-folder reason,
    /// 2 move workspace.
    pr_move_gate(has_project_id: bool, target_found: bool, folder_empty: bool) {
        if !has_project_id { 0 }
        else if !target_found || folder_empty { 1 } else { 2 }
    }
);
plan!(
    /// Move session key source: 0 session id, 1 stored key trimmed.
    pr_move_key(stored_nonempty: bool) { i64::from(stored_nonempty) }
);
plan!(
    /// Reconcile preserve decision for one latest project. The archived
    /// asymmetry is load-bearing: in the active list a project that was
    /// archived at start counts as changed, in the archived list one that
    /// was NOT archived at start counts as changed. 0 do not preserve,
    /// 1 preserve into active, 2 preserve into archived.
    pr_reconcile_preserve(authoritative: bool, in_archived_list: bool, pending_prefix: bool, at_start_present: bool, same_project: bool, start_archived: bool) {
        if same_project && !at_start_present { return -1; }
        if start_archived && !at_start_present { return -1; }
        if authoritative { return 0; }
        let changed = at_start_present
            && (!same_project || start_archived != in_archived_list);
        if pending_prefix || !at_start_present || changed {
            if in_archived_list { 2 } else { 1 }
        } else { 0 }
    }
);
plan!(
    /// Optimistic overlay in reconcile: 0 nothing, 1 remove id, 2 preserve
    /// into active, 3 preserve into archived.
    pr_reconcile_optimistic(has_optimistic_id: bool, authoritative: bool, project_found: bool, in_archived: bool) {
        if !has_optimistic_id || authoritative { 0 }
        else if !project_found { 1 }
        else if in_archived { 3 } else { 2 }
    }
);
plan!(
    /// Concurrent deletion preserve: 0 keep snapshot row, 1 remove it.
    pr_reconcile_remove(authoritative: bool, latest_contains: bool) {
        i64::from(!authoritative && !latest_contains)
    }
);
plan!(
    /// Active id source: 0 snapshot, 1 latest.
    pr_active_source(changes_active_id: bool, latest_active_eq_start: bool) {
        i64::from(changes_active_id || !latest_active_eq_start)
    }
);
plan!(
    /// Restore-project plan: low bits 0 insert none, 1 insert into
    /// projects, 2 insert into archived; bit 2 (value 4) take previous
    /// active id instead of latest.
    pr_restore_plan(previous_project_index: i64, previous_archived_index: i64, restore_active_id: bool) {
        if previous_project_index < -1 || previous_archived_index < -1 { return -1; }
        let insert = if previous_project_index >= 0 { 1 }
            else if previous_archived_index >= 0 { 2 } else { 0 };
        insert | i64::from(restore_active_id) << 2
    }
);
plan!(
    /// Confirmed-cache projection bits: 1 restore optimistic project from
    /// baseline, 2 restore baseline active id.
    pr_confirmed_cache(has_optimistic: bool, has_project_id: bool, changes_active_id: bool) {
        if !has_optimistic && (has_project_id || changes_active_id) { return -1; }
        if !has_optimistic { 0 }
        else { i64::from(has_project_id) | i64::from(changes_active_id) << 1 }
    }
);
plan!(
    /// Sessions entry: 0 return cached, 1 return unsupported view,
    /// 2 return in-flight, 3 start read.
    pr_sessions_gate(has_cached: bool, refresh: bool, support_unsupported: bool, sessions_unsupported: bool, has_in_flight: bool) {
        if has_cached && !refresh { 0 }
        else if support_unsupported || sessions_unsupported { 1 }
        else if has_in_flight { 2 } else { 3 }
    }
);
plan!(
    /// Sessions read outcome by kind (0 success, 1 unsupported, 2 error):
    /// 0 recurse with refresh, 1 return view and cache it, 2 return view
    /// without caching (closed), 3 mark sessions unsupported and return
    /// unsupported view (even when closed), 4 return stale error view.
    pr_sessions_apply(kind: i64, closed: bool, placement_eq: bool) {
        if !(0..=2).contains(&kind) { return -1; }
        if !closed && !placement_eq { return 0; }
        match kind {
            0 => if closed { 2 } else { 1 },
            1 => 3,
            _ => 4,
        }
    }
);
plan!(
    /// Sessions list source: 0 empty, 1 grouped lanes, 2 preview list.
    pr_sessions_source(has_tree: bool, grouped_nonempty: bool) {
        if grouped_nonempty && !has_tree { return -1; }
        if !has_tree { 0 } else if grouped_nonempty { 1 } else { 2 }
    }
);
plan!(
    /// Cache read: 0 stale empty view, 1 decode snapshot.
    pr_cache_code(has_raw: bool, raw_empty: bool, decoded_is_map: bool) {
        if raw_empty && !has_raw { return -1; }
        if decoded_is_map && (!has_raw || raw_empty) { return -1; }
        i64::from(has_raw && !raw_empty && decoded_is_map)
    }
);
plan!(
    /// Cache write row: 0 include, 1 skip pending placeholder.
    pr_cache_row(pending_prefix: bool) { i64::from(pending_prefix) }
);
plan!(
    /// Emit: 0 return current untouched (closed), 1 store and add to
    /// stream, 2 store only (controller closed).
    pr_emit_close(closed: bool, controller_closed: bool) {
        if closed { 0 } else if controller_closed { 2 } else { 1 }
    }
);
plan!(
    /// Close: 0 already closed, 1 await pending cache write then close,
    /// 2 close now.
    pr_close_gate(closed: bool, has_pending_write: bool) {
        if closed { 0 } else if has_pending_write { 1 } else { 2 }
    }
);
plan!(
    /// Queue cache write: 0 return completed (closed), 1 queue write.
    pr_queue_plan(closed: bool) { i64::from(!closed) }
);
plan!(
    /// Require-supported gate: 0 proceed, 1 throw unsupported.
    pr_require_supported(support_unsupported: bool) { i64::from(support_unsupported) }
);
plan!(
    /// Archive direction: 0 archive, 1 restore.
    pr_archive_plan(restore: bool) { i64::from(restore) }
);
plan!(
    /// Migration entry by stage (0 resolve target, 1 bind sessions):
    /// 0 create project, 1 use matched project, 2 move sessions,
    /// 3 folder-empty failure per session.
    pr_migration_entry(stage: i64, has_matched: bool, folder_empty: bool) {
        if !(0..=1).contains(&stage) { return -1; }
        if stage == 0 { i64::from(has_matched) }
        else if folder_empty { 3 } else { 2 }
    }
);
plan!(
    /// Migration plan entry creation flag: 0 matched, 1 needs creation.
    pr_migration_needs_creation(has_matched: bool) { i64::from(!has_matched) }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refresh_and_overview() {
        assert_eq!(pr_refresh_apply(false, true, false), 0);
        assert_eq!(pr_refresh_fallback(true, true, false, true), 0);
        assert_eq!(pr_refresh_fallback(false, true, false, false), 3);
        assert_eq!(pr_overview_gate(true, true, false, false, true), 0);
        assert_eq!(pr_overview_gate(false, false, false, false, true), 2);
        assert_eq!(pr_overview_apply(false, false, false, false), 3);
        assert_eq!(pr_overview_apply(false, false, true, false), 2);
        assert_eq!(pr_overview_unsupported(true, true, true), 2);
        assert_eq!(pr_newer_overview(false, 3, 2, true), 1);
        assert_eq!(pr_newer_overview(false, 3, 2, false), 0);
    }

    #[test]
    fn create_and_rollback() {
        assert_eq!(pr_adopt_path_code(false, false), 2);
        assert_eq!(pr_create_folder(true, true, false, false), 1);
        assert_eq!(pr_create_folder(false, false, true, true), 2);
        // Full truth table: unreachable (false, true) declines to the
        // Dart fallback, which would return 1 there.
        assert_eq!(pr_create_folderless(true, true), 1);
        assert_eq!(pr_create_folderless(true, false), 0);
        assert_eq!(pr_create_folderless(false, false), 0);
        assert_eq!(pr_create_folderless(false, true), -1);
        assert_eq!(pr_create_row(true, true), 0);
        assert_eq!(pr_rename_rollback(true, false), 0);
        assert_eq!(pr_move_gate(false, false, true), 0);
        assert_eq!(pr_move_gate(true, true, false), 2);
    }

    #[test]
    fn reconcile_asymmetry() {
        // Active list, was archived at start, unchanged: changed -> preserve.
        assert_eq!(pr_reconcile_preserve(false, false, false, true, true, true), 1);
        // Archived list, was archived at start, unchanged: not changed.
        assert_eq!(pr_reconcile_preserve(false, true, false, true, true, true), 0);
        // Archived list, was active at start, unchanged: changed -> preserve.
        assert_eq!(pr_reconcile_preserve(false, true, false, true, true, false), 2);
        // Authoritative id never preserved; pending always preserved.
        assert_eq!(pr_reconcile_preserve(true, false, true, false, false, false), 0);
        assert_eq!(pr_reconcile_preserve(false, false, true, true, true, false), 1);
        assert_eq!(pr_reconcile_optimistic(true, false, false, false), 1);
        assert_eq!(pr_reconcile_remove(false, false), 1);
        assert_eq!(pr_active_source(false, true), 0);
        assert_eq!(pr_restore_plan(-1, 2, true), 6);
        assert_eq!(pr_restore_plan(-2, -1, false), -1);
        assert_eq!(pr_confirmed_cache(true, true, true), 3);
        assert_eq!(pr_confirmed_cache(false, true, false), -1);
    }

    #[test]
    fn sessions_and_misc() {
        assert_eq!(pr_sessions_gate(true, false, true, false, true), 0);
        assert_eq!(pr_sessions_gate(false, false, false, true, true), 1);
        // Unsupported is marked even when closed; placement move recurses
        // only while open.
        assert_eq!(pr_sessions_apply(1, true, true), 3);
        assert_eq!(pr_sessions_apply(1, false, false), 0);
        assert_eq!(pr_sessions_apply(0, true, true), 2);
        assert_eq!(pr_sessions_apply(2, false, true), 4);
        assert_eq!(pr_sessions_source(true, false), 2);
        assert_eq!(pr_cache_code(true, false, false), 0);
        assert_eq!(pr_emit_close(false, true), 2);
        assert_eq!(pr_close_gate(false, true), 1);
        assert_eq!(pr_migration_entry(1, true, true), 3);
        assert_eq!(pr_migration_needs_creation(false), 1);
    }
}
