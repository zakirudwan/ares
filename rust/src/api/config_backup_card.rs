//! Pure decisions from `core/widgets/config_backup_card.dart`. Only flags
//! and codes cross; passphrases, backup contents, destination, summary,
//! error messages and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn cbc_export_submit_code(trim_empty: bool, too_short: bool, matches: bool) -> i64 {
    if trim_empty {
        0
    } else if too_short {
        1
    } else if !matches {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_import_rejected(trim_empty: bool) -> bool {
    trim_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_obscure_icon_code(obscure: bool) -> i64 {
    if obscure { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_obscure_tooltip_code(obscure: bool) -> i64 {
    if obscure { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_next_obscure(obscure: bool) -> bool {
    !obscure
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_export_error_shown(error_null: bool) -> bool {
    !error_null
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_import_error_shown(error_null: bool) -> bool {
    !error_null
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_mode_apply(value_null: bool) -> bool {
    !value_null
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_export_choice_proceed(choice_null: bool, mounted: bool) -> bool {
    !choice_null && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_import_contents_proceed(contents_null: bool, mounted: bool) -> bool {
    !contents_null && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_import_choice_proceed(choice_null: bool, mounted: bool) -> bool {
    !choice_null && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_export_result_apply(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_export_failure_apply(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_import_result_apply(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_import_failure_apply(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_destination_status_code(destination_null: bool) -> i64 {
    if destination_null { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_busy_child_code(busy: bool) -> i64 {
    if busy { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_status_shown(status_null: bool) -> bool {
    !status_null
}
#[flutter_rust_bridge::frb(sync)]
pub fn cbc_card_error_shown(error_null: bool) -> bool {
    !error_null
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn config_backup_card_decisions() {
        // Export precedence: empty beats short beats mismatch.
        assert_eq!(cbc_export_submit_code(true, true, false), 0);
        assert_eq!(cbc_export_submit_code(false, true, false), 1);
        assert_eq!(cbc_export_submit_code(false, false, false), 2);
        assert_eq!(cbc_export_submit_code(false, false, true), 3);
        assert!(cbc_import_rejected(true));
        assert!(!cbc_import_rejected(false));
        assert_eq!(cbc_obscure_icon_code(true), 0);
        assert_eq!(cbc_obscure_icon_code(false), 1);
        assert_eq!(cbc_obscure_tooltip_code(true), 0);
        assert_eq!(cbc_obscure_tooltip_code(false), 1);
        assert!(!cbc_next_obscure(true));
        assert!(cbc_next_obscure(false));
        assert!(cbc_export_error_shown(false));
        assert!(!cbc_export_error_shown(true));
        assert!(cbc_import_error_shown(false));
        assert!(!cbc_import_error_shown(true));
        assert!(cbc_mode_apply(false));
        assert!(!cbc_mode_apply(true));
        assert!(cbc_export_choice_proceed(false, true));
        assert!(!cbc_export_choice_proceed(true, true));
        assert!(!cbc_export_choice_proceed(false, false));
        assert!(cbc_import_contents_proceed(false, true));
        assert!(!cbc_import_contents_proceed(true, true));
        assert!(!cbc_import_contents_proceed(false, false));
        assert!(cbc_import_choice_proceed(false, true));
        assert!(!cbc_import_choice_proceed(true, true));
        assert!(!cbc_import_choice_proceed(false, false));
        assert!(cbc_export_result_apply(true));
        assert!(!cbc_export_result_apply(false));
        assert!(cbc_export_failure_apply(true));
        assert!(!cbc_export_failure_apply(false));
        assert!(cbc_import_result_apply(true));
        assert!(!cbc_import_result_apply(false));
        assert!(cbc_import_failure_apply(true));
        assert!(!cbc_import_failure_apply(false));
        assert_eq!(cbc_destination_status_code(true), 0);
        assert_eq!(cbc_destination_status_code(false), 1);
        assert_eq!(cbc_busy_child_code(true), 0);
        assert_eq!(cbc_busy_child_code(false), 1);
        assert!(cbc_status_shown(false));
        assert!(!cbc_status_shown(true));
        assert!(cbc_card_error_shown(false));
        assert!(!cbc_card_error_shown(true));
    }
}
