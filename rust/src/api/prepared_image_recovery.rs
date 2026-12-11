//! Prepared image recovery decisions from
//! `lib/core/widgets/prepared_image_recovery.dart`.
//!
//! Widget tree, l10n text, target keys, revision objects,
//! store identity and callbacks stay Dart; only flags cross.
//! The Dart side computes each flag behind the original
//! short-circuit guards, so `revision()`/`current()` are
//! called exactly when the original called them.

/// didUpdateWidget branch: 2 retarget (hide + recheck),
/// 1 revision only (recheck, button stays), 0 idle.
#[flutter_rust_bridge::frb(sync)]
pub fn pir_update_code(
    target_key_changed: bool,
    store_changed: bool,
    revision_changed: bool,
) -> i64 {
    if target_key_changed || store_changed {
        2
    } else if revision_changed {
        1
    } else {
        0
    }
}

/// Check completion: 2 apply + release waiters, 1 abandon +
/// release waiters (unmounted/stale target but latest
/// generation), 0 discard silently, waiters held.
#[flutter_rust_bridge::frb(sync)]
pub fn pir_check_completion_code(
    mounted: bool,
    target_stale: bool,
    generation_is_latest: bool,
) -> i64 {
    if !mounted || target_stale {
        i64::from(generation_is_latest)
    } else if generation_is_latest {
        2
    } else {
        0
    }
}

/// List result in open(): 0 abort, 1 empty snackbar,
/// 2 show the chooser sheet.
#[flutter_rust_bridge::frb(sync)]
pub fn pir_list_result_code(mounted: bool, current: bool, has_entries: bool) -> i64 {
    if !mounted || !current {
        0
    } else if !has_entries {
        1
    } else {
        2
    }
}

/// Sheet choice: 0 abort, 1 discard flow, 2 restore flow.
#[flutter_rust_bridge::frb(sync)]
pub fn pir_choice_result_code(
    mounted: bool,
    current: bool,
    has_choice: bool,
    discard: bool,
) -> i64 {
    if !mounted || !current || !has_choice {
        0
    } else if discard {
        1
    } else {
        2
    }
}

/// Restore result: 0 nothing, 1 removeAll drafts,
/// 2 install drafts. An empty (non-null) draft list still
/// installs; has_drafts is a null check, not isNotEmpty.
#[flutter_rust_bridge::frb(sync)]
pub fn pir_restore_code(has_drafts: bool, current: bool) -> i64 {
    if !has_drafts {
        0
    } else if !current {
        1
    } else {
        2
    }
}

/// Build branch: 0 shrink, 1 button shown disabled (busy
/// forces the button visible), 2 button shown enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pir_build_code(busy: bool, recoverable: bool, checked_target_matches: bool) -> i64 {
    if busy {
        1
    } else if !recoverable || !checked_target_matches {
        0
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pir_codes() {
        // Retarget wins over revision, even unreachable combos.
        assert_eq!(pir_update_code(true, false, true), 2);
        assert_eq!(pir_update_code(false, true, true), 2);
        assert_eq!(pir_update_code(true, true, false), 2);
        assert_eq!(pir_update_code(false, false, true), 1);
        assert_eq!(pir_update_code(false, false, false), 0);

        // Unmounted/stale: release only when latest.
        assert_eq!(pir_check_completion_code(false, false, true), 1);
        assert_eq!(pir_check_completion_code(false, false, false), 0);
        assert_eq!(pir_check_completion_code(true, true, true), 1);
        assert_eq!(pir_check_completion_code(true, true, false), 0);
        assert_eq!(pir_check_completion_code(false, true, true), 1);
        // Mounted + fresh: apply only when latest.
        assert_eq!(pir_check_completion_code(true, false, true), 2);
        assert_eq!(pir_check_completion_code(true, false, false), 0);

        // List: abort wins, then empty, then sheet.
        assert_eq!(pir_list_result_code(false, true, true), 0);
        assert_eq!(pir_list_result_code(true, false, true), 0);
        assert_eq!(pir_list_result_code(true, true, false), 1);
        assert_eq!(pir_list_result_code(true, true, true), 2);

        // Choice: abort wins, discard before restore.
        assert_eq!(pir_choice_result_code(false, true, true, true), 0);
        assert_eq!(pir_choice_result_code(true, false, true, false), 0);
        assert_eq!(pir_choice_result_code(true, true, false, true), 0);
        assert_eq!(pir_choice_result_code(true, true, true, true), 1);
        assert_eq!(pir_choice_result_code(true, true, true, false), 2);

        // Restore: null drafts nothing, stale removes, else install.
        assert_eq!(pir_restore_code(false, false), 0);
        assert_eq!(pir_restore_code(false, true), 0);
        assert_eq!(pir_restore_code(true, false), 1);
        assert_eq!(pir_restore_code(true, true), 2);

        // Build: busy forces disabled button over everything.
        assert_eq!(pir_build_code(true, false, false), 1);
        assert_eq!(pir_build_code(true, true, true), 1);
        assert_eq!(pir_build_code(false, false, true), 0);
        assert_eq!(pir_build_code(false, true, false), 0);
        assert_eq!(pir_build_code(false, false, false), 0);
        assert_eq!(pir_build_code(false, true, true), 2);
    }
}
