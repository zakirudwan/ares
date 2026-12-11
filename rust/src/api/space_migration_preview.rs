//! Pure decisions from `core/widgets/space_migration_preview.dart`.
//! Only flags/codes/counts cross; names/text/l10n/error stay Dart.
//! Tri-state bool contract: -1=null, 0=false, 1=true.

#[flutter_rust_bridge::frb(sync)]
pub fn smp_summary_projects_code(projects_to_create: i64) -> i64 {
    if projects_to_create == 0 {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_run_guard_code(has_migrate: bool, migrating: bool) -> i64 {
    if has_migrate && !migrating {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_apply_result_code(mounted: bool) -> i64 {
    if mounted {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_finally_reset_code(mounted: bool) -> i64 {
    if mounted {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_body_code(plan_empty: bool) -> i64 {
    if plan_empty {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_empty_dismiss_code(has_dismiss: bool) -> i64 {
    if has_dismiss {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_result_card_code(has_result: bool) -> i64 {
    if has_result {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_result_title_code(is_complete: bool) -> i64 {
    if is_complete {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_unlinked_code(unlinked_sessions: i64) -> i64 {
    if unlinked_sessions > 0 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_error_card_code(has_error: bool) -> i64 {
    if has_error {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_migrate_button_code(has_migrate: bool, result_complete_code: i64) -> i64 {
    if has_migrate && result_complete_code != 1 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_migrate_enabled_code(migrating: bool) -> i64 {
    if migrating {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_migrate_busy_code(migrating: bool) -> i64 {
    if migrating {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_dismiss_button_code(has_dismiss: bool) -> i64 {
    if has_dismiss {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_dismiss_enabled_code(migrating: bool) -> i64 {
    if migrating {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn smp_entry_matched_code(matched_null: bool) -> i64 {
    if matched_null {
        0
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn space_migration_preview_decisions() {
        assert_eq!(smp_summary_projects_code(0), 0);
        assert_eq!(smp_summary_projects_code(3), 1);
        assert_eq!(smp_summary_projects_code(-1), 1);
        assert_eq!(smp_run_guard_code(true, false), 1);
        assert_eq!(smp_run_guard_code(true, true), 0);
        assert_eq!(smp_run_guard_code(false, false), 0);
        assert_eq!(smp_apply_result_code(true), 1);
        assert_eq!(smp_apply_result_code(false), 0);
        assert_eq!(smp_finally_reset_code(true), 1);
        assert_eq!(smp_finally_reset_code(false), 0);
        assert_eq!(smp_body_code(true), 0);
        assert_eq!(smp_body_code(false), 1);
        assert_eq!(smp_empty_dismiss_code(true), 1);
        assert_eq!(smp_empty_dismiss_code(false), 0);
        assert_eq!(smp_result_card_code(true), 1);
        assert_eq!(smp_result_card_code(false), 0);
        assert_eq!(smp_result_title_code(true), 0);
        assert_eq!(smp_result_title_code(false), 1);
        assert_eq!(smp_unlinked_code(1), 1);
        assert_eq!(smp_unlinked_code(0), 0);
        assert_eq!(smp_unlinked_code(-2), 0);
        assert_eq!(smp_error_card_code(true), 1);
        assert_eq!(smp_error_card_code(false), 0);
        // Button hidden only when complete is exactly true.
        assert_eq!(smp_migrate_button_code(true, -1), 1);
        assert_eq!(smp_migrate_button_code(true, 0), 1);
        assert_eq!(smp_migrate_button_code(true, 1), 0);
        assert_eq!(smp_migrate_button_code(false, -1), 0);
        assert_eq!(smp_migrate_enabled_code(true), 0);
        assert_eq!(smp_migrate_enabled_code(false), 1);
        assert_eq!(smp_migrate_busy_code(true), 1);
        assert_eq!(smp_migrate_busy_code(false), 0);
        assert_eq!(smp_dismiss_button_code(true), 1);
        assert_eq!(smp_dismiss_button_code(false), 0);
        assert_eq!(smp_dismiss_enabled_code(true), 0);
        assert_eq!(smp_dismiss_enabled_code(false), 1);
        assert_eq!(smp_entry_matched_code(true), 0);
        assert_eq!(smp_entry_matched_code(false), 1);
    }
}
