//! Pure decisions from `session_history_page.dart`. Only flags, codes and
//! counts cross the bridge; ids, hashes, titles, paths and content stay in
//! Dart (equality and emptiness are computed there).

/// Failure reason group: 0 unsupported, 1 denied, 2 changed, 3 unbound,
/// 4 invalid, 5 unavailable. Input is the WorkspaceFailure index
/// (stale 0, mismatch 1, unbound 2, unsupported 3, denied 4, ineligible 5,
/// unavailable 6, invalid 7, insecure 8).
#[flutter_rust_bridge::frb(sync)]
pub fn sh_reason_group(code: i64) -> i64 {
    match code {
        3 => 0,
        4 | 5 | 8 => 1,
        0 | 1 => 2,
        2 => 3,
        7 => 4,
        _ => 5,
    }
}

/// A section load rethrows when the owner is gone or access is denied (4).
#[flutter_rust_bridge::frb(sync)]
pub fn sh_section_rethrow(is_current: bool, code: i64) -> bool {
    !is_current || code == 4
}

/// Foreign import unsupported reason (3).
#[flutter_rust_bridge::frb(sync)]
pub fn sh_foreign_unsupported(code: i64) -> bool { code == 3 }

/// Stored session present.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_has_stored(present: bool) -> bool { present }

/// Section unavailable when its read came back null.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_section_unavailable(is_null: bool) -> bool { is_null }

/// Lineage unavailable only for a stored session with null lineage.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_lineage_unavailable(has_stored: bool, is_null: bool) -> bool {
    has_stored && is_null
}

/// Confirm dialog accepted only on true while still mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_confirm_yes(code: i64, mounted: bool) -> bool { code == 1 && mounted }

/// Branch/rewind blocked without target, row, or while busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_row_action_blocked(has_target: bool, has_row: bool, busy: bool) -> bool {
    !has_target || !has_row || busy
}

/// Confirmed action proceeds only while the target is current.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_confirmed_current(confirmed: bool, is_current: bool) -> bool {
    confirmed && is_current
}

/// Branch title kept only when non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_title_kept(empty: bool) -> bool { !empty }

/// Diff result applies when mounted, current and same checkpoint.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_diff_apply(mounted: bool, is_current: bool, same: bool) -> bool {
    mounted && is_current && same
}

/// Diff failure applies when mounted and same checkpoint.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_diff_failed_apply(mounted: bool, same: bool) -> bool { mounted && same }

/// Empty diff shows the none text.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_diff_empty(empty: bool) -> bool { empty }

/// Restore offered with hash and shown diff, not failed, not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_can_restore(has_hash: bool, has_diff: bool, failed: bool, busy: bool) -> bool {
    has_hash && has_diff && !failed && !busy
}

/// Restore blocked without target, hash or restore readiness.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_restore_blocked(has_target: bool, has_hash: bool, can_restore: bool) -> bool {
    !has_target || !has_hash || !can_restore
}

/// Removed count positive (notice variant and reload trigger).
#[flutter_rust_bridge::frb(sync)]
pub fn sh_removed_positive(has_removed: bool, removed: i64) -> bool {
    has_removed && removed > 0
}

/// Export blocked without target or while busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_export_blocked(has_target: bool, busy: bool) -> bool { !has_target || busy }

/// Export outcome saved (index 0).
#[flutter_rust_bridge::frb(sync)]
pub fn sh_export_saved(code: i64) -> bool { code == 0 }

/// Foreign reload applies when mounted, current and same source.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_reload_apply(mounted: bool, is_current: bool, same_source: bool) -> bool {
    mounted && is_current && same_source
}

/// Load-more blocked without target, page, next offset, or while loading.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_load_more_blocked(
    has_target: bool,
    has_page: bool,
    has_next: bool,
    loading: bool,
) -> bool {
    !has_target || !has_page || !has_next || loading
}

/// Unreadable counts add across pages.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_unreadable_total(a: i64, b: i64) -> i64 { a + b }

/// Foreign preview applies when mounted, current and same selection.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_preview_apply(mounted: bool, is_current: bool, same: bool) -> bool {
    mounted && is_current && same
}

/// Import blocked without target, selection, preview, or while busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_import_blocked(
    has_target: bool,
    has_id: bool,
    has_preview: bool,
    busy: bool,
) -> bool {
    !has_target || !has_id || !has_preview || busy
}

/// Already-imported variant chosen when a prior import exists.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_import_existing(present: bool) -> bool { present }

/// Open-session blocked without callback or when unmounted.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_open_blocked(has_callback: bool, mounted: bool) -> bool {
    !has_callback || !mounted
}

/// Empty search query shows every foreign row.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_visible_all(query_empty: bool) -> bool { query_empty }

/// Refresh enabled when neither loading nor busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_refresh_enabled(loading: bool, busy: bool) -> bool { !loading && !busy }

/// Open-session button shown with callback and an openable session.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_open_shown(has_callback: bool, has_openable: bool) -> bool {
    has_callback && has_openable
}

/// Messages header state: 0 unavailable, 1 none, 2 mutate hint, 3 plain.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_messages_state(unavailable: bool, count: i64, can_mutate: bool) -> i64 {
    if unavailable {
        0
    } else if count <= 0 {
        1
    } else if can_mutate {
        2
    } else {
        3
    }
}

/// User role label chosen.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_role_user(is_user: bool) -> bool { is_user }

/// Branch/rewind buttons enabled with a selected row and not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_row_buttons_enabled(has_row: bool, busy: bool) -> bool { has_row && !busy }

/// Checkpoints header state: 0 unavailable, 1 none, 2 list.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_checkpoints_state(unavailable: bool, count: i64) -> i64 {
    if unavailable {
        0
    } else if count <= 0 {
        1
    } else {
        2
    }
}

/// Checkpoint label falls back to hash when empty.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_label_fallback(empty: bool) -> bool { empty }

/// Diff failed notice shown.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_diff_failed_shown(has_hash: bool, failed: bool) -> bool { has_hash && failed }

/// Diff loading notice shown.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_diff_loading_shown(has_hash: bool, failed: bool, has_diff: bool) -> bool {
    has_hash && !failed && !has_diff
}

/// Restore controls shown when checkpoints exist.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_restore_section_shown(count: i64) -> bool { count > 0 }

/// Checkbox value true only on an explicit true.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_checkbox_value(code: i64) -> bool { code == 1 }

/// Foreign meta line variant: 0 destination only, 1 reading host.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_foreign_meta_code(has_page: bool) -> i64 { if has_page { 1 } else { 0 } }

/// Foreign search field shown with rows or an active query.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_search_shown(count: i64, query_nonempty: bool) -> bool {
    count > 0 || query_nonempty
}

/// Foreign list state: 0 error, 1 empty, 2 empty-no-match, 3 rows.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_foreign_list_state(
    has_error: bool,
    has_page: bool,
    visible_count: i64,
    query_trim_empty: bool,
) -> i64 {
    if has_error {
        0
    } else if has_page && visible_count <= 0 {
        if query_trim_empty { 1 } else { 2 }
    } else {
        3
    }
}

/// Foreign subtitle source: 0 cwd, 1 excerpt, 2 none.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_subtitle_code(cwd_nonempty: bool, excerpt_nonempty: bool) -> i64 {
    if cwd_nonempty {
        0
    } else if excerpt_nonempty {
        1
    } else {
        2
    }
}

/// Load-more button shown with a next offset.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_load_more_shown(has_next: bool) -> bool { has_next }

/// Import button enabled with a preview and not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_import_enabled(has_preview: bool, busy: bool) -> bool {
    has_preview && !busy
}

/// Import button open label when already imported.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_import_open_label(present: bool) -> bool { present }

/// Lineage empty notice when no rows.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_lineage_empty(count: i64) -> bool { count <= 0 }

/// Lineage rows tappable with an open callback.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_lineage_can_open(has_callback: bool) -> bool { has_callback }

/// Preview directory line shown with a cwd.
#[flutter_rust_bridge::frb(sync)]
pub fn sh_preview_cwd_shown(has_cwd: bool) -> bool { has_cwd }

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reason_groups() {
        assert_eq!(sh_reason_group(3), 0);
        assert_eq!(sh_reason_group(4), 1);
        assert_eq!(sh_reason_group(8), 1);
        assert_eq!(sh_reason_group(5), 1);
        assert_eq!(sh_reason_group(0), 2);
        assert_eq!(sh_reason_group(1), 2);
        assert_eq!(sh_reason_group(2), 3);
        assert_eq!(sh_reason_group(7), 4);
        assert_eq!(sh_reason_group(6), 5);
    }

    #[test]
    fn gates() {
        assert!(sh_section_rethrow(false, 6));
        assert!(sh_section_rethrow(true, 4));
        assert!(!sh_section_rethrow(true, 3));
        assert!(sh_can_restore(true, true, false, false));
        assert!(!sh_can_restore(true, true, true, false));
        assert!(!sh_removed_positive(false, 3));
        assert!(sh_removed_positive(true, 3));
        assert!(!sh_removed_positive(true, 0));
        assert_eq!(sh_messages_state(true, 5, true), 0);
        assert_eq!(sh_messages_state(false, 0, true), 1);
        assert_eq!(sh_messages_state(false, 5, true), 2);
        assert_eq!(sh_messages_state(false, 5, false), 3);
        assert_eq!(sh_checkpoints_state(false, 0), 1);
        assert_eq!(sh_foreign_list_state(true, true, 0, true), 0);
        assert_eq!(sh_foreign_list_state(false, true, 0, false), 2);
        assert_eq!(sh_foreign_list_state(false, false, 0, true), 3);
        assert_eq!(sh_subtitle_code(false, true), 1);
        assert_eq!(sh_unreadable_total(2, 3), 5);
        assert!(!sh_diff_loading_shown(true, true, false));
        assert!(sh_diff_loading_shown(true, false, false));
    }
}
