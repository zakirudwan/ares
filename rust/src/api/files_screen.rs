//! Pure decisions from `core/screens/files_screen.dart`.
//! Only flags/codes/counts cross; paths, names, text, branch and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn fscr_reload_needed(identical_files: bool, directory_equal: bool) -> bool { !identical_files || !directory_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_owns(mounted: bool, generation_equal: bool) -> bool { mounted && generation_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_root_code(directory_is_null: bool) -> i64 { if directory_is_null { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_listing_ok(all_children: bool) -> bool { all_children }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_audio_skip(extension_not_empty: bool) -> bool { extension_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_preview_changed(path_equal: bool) -> bool { !path_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_back_code(selected_present: bool, parents_not_empty: bool) -> i64 { if selected_present { 0 } else if parents_not_empty { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_download_blocked(selected_is_null: bool, downloading: bool) -> bool { selected_is_null || downloading }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_download_stale(mounted: bool, generation_equal: bool, route_inactive: bool) -> bool { !mounted || !generation_equal || route_inactive }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_saver_code(saver_present: bool) -> i64 { if saver_present { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_destination_missing(destination_is_null: bool, destination_empty: bool) -> bool { destination_is_null || destination_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_snack_allowed(mounted: bool, generation_equal: bool) -> bool { mounted && generation_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_directory_empty(count: i64) -> bool { count == 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_entry_tap_code(is_directory: bool) -> i64 { if is_directory { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_entry_icon_code(is_directory: bool) -> i64 { if is_directory { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_audio_source_code(is_client: bool) -> i64 { if is_client { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_file_content_code(audio_not_empty: bool, error_present: bool, preview_present: bool, preview_binary: bool, markdown: bool) -> i64 {
    if audio_not_empty { 0 } else if error_present { 1 } else if preview_present && !preview_binary && markdown { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_text_code(binary_true: bool, text_is_null: bool) -> i64 { if binary_true { 0 } else if text_is_null { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_language_chip_shown(preview_present: bool) -> bool { preview_present }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_truncated_chip_shown(truncated_true: bool) -> bool { truncated_true }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_download_enabled(downloading: bool) -> bool { !downloading }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_add_chat_shown(callback_present: bool) -> bool { callback_present }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_add_chat_disabled(preview_is_null: bool, audio_empty: bool) -> bool { preview_is_null && audio_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_body_code(loading: bool, error_present: bool, selected_present: bool) -> i64 {
    if loading { 0 } else if error_present && !selected_present { 1 } else if selected_present { 3 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_retry_code(path_is_null: bool) -> i64 { if path_is_null { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_appbar_bottom_shown(selected_present: bool, path_present: bool) -> bool { !selected_present && path_present }
#[flutter_rust_bridge::frb(sync)]
pub fn fscr_branch_shown(branch_present: bool) -> bool { branch_present }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fscr_decisions() {
        assert!(fscr_reload_needed(false, true)); assert!(fscr_reload_needed(true, false)); assert!(!fscr_reload_needed(true, true));
        assert!(fscr_owns(true, true)); assert!(!fscr_owns(false, true)); assert!(!fscr_owns(true, false));
        assert_eq!(fscr_root_code(true), 0); assert_eq!(fscr_root_code(false), 1);
        assert!(fscr_listing_ok(true)); assert!(!fscr_listing_ok(false));
        assert!(fscr_audio_skip(true)); assert!(fscr_preview_changed(false)); assert!(!fscr_preview_changed(true));
        assert_eq!(fscr_back_code(true, true), 0); assert_eq!(fscr_back_code(false, true), 1); assert_eq!(fscr_back_code(false, false), 2);
        assert!(fscr_download_blocked(true, false)); assert!(fscr_download_blocked(false, true)); assert!(!fscr_download_blocked(false, false));
        assert!(fscr_download_stale(false, true, false)); assert!(fscr_download_stale(true, false, false)); assert!(fscr_download_stale(true, true, true)); assert!(!fscr_download_stale(true, true, false));
        assert_eq!(fscr_saver_code(true), 1); assert_eq!(fscr_saver_code(false), 0);
        assert!(fscr_destination_missing(true, false)); assert!(fscr_destination_missing(false, true)); assert!(!fscr_destination_missing(false, false));
        assert!(fscr_snack_allowed(true, true)); assert!(!fscr_snack_allowed(true, false));
        assert!(fscr_directory_empty(0)); assert!(!fscr_directory_empty(2));
        assert_eq!(fscr_entry_tap_code(true), 1); assert_eq!(fscr_entry_icon_code(false), 0);
        assert_eq!(fscr_audio_source_code(true), 1); assert_eq!(fscr_audio_source_code(false), 0);
        assert_eq!(fscr_file_content_code(true, true, true, false, true), 0);
        assert_eq!(fscr_file_content_code(false, true, true, false, true), 1);
        assert_eq!(fscr_file_content_code(false, false, true, false, true), 2);
        assert_eq!(fscr_file_content_code(false, false, true, true, true), 3);
        assert_eq!(fscr_file_content_code(false, false, false, false, true), 3);
        assert_eq!(fscr_text_code(true, true), 0); assert_eq!(fscr_text_code(false, true), 1); assert_eq!(fscr_text_code(false, false), 2);
        assert!(fscr_language_chip_shown(true)); assert!(fscr_truncated_chip_shown(true));
        assert!(fscr_download_enabled(false)); assert!(!fscr_download_enabled(true));
        assert!(fscr_add_chat_shown(true)); assert!(fscr_add_chat_disabled(true, true)); assert!(!fscr_add_chat_disabled(false, true));
        assert_eq!(fscr_body_code(true, true, true), 0); assert_eq!(fscr_body_code(false, true, false), 1);
        assert_eq!(fscr_body_code(false, true, true), 3); assert_eq!(fscr_body_code(false, false, false), 2);
        assert_eq!(fscr_retry_code(true), 0); assert_eq!(fscr_retry_code(false), 1);
        assert!(fscr_appbar_bottom_shown(false, true)); assert!(!fscr_appbar_bottom_shown(true, true));
        assert!(fscr_branch_shown(true)); assert!(!fscr_branch_shown(false));
    }
}
