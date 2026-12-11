//! Pure decisions from `core/widgets/share_text_review_sheet.dart`.
//! Only flags/codes/counts cross; shared text/file names/media types/paths,
//! l10n, icons, enums, Navigator and callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn strs_prompt_branch_code(text_trimmed_empty: bool, has_attachments: bool) -> i64 {
    if text_trimmed_empty && has_attachments { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn strs_preview_code(text_trimmed_empty: bool) -> i64 {
    if text_trimmed_empty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn strs_attachments_section_code(file_count: i64) -> i64 {
    if file_count > 0 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn strs_file_icon_code(is_image: bool) -> i64 {
    if is_image { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn strs_chip_selected_code(is_selected_action: bool) -> i64 {
    if is_selected_action { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn strs_mode_change_code(mode_is_null: bool) -> i64 {
    if mode_is_null { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn strs_project_code(project_chat_enabled: bool) -> i64 {
    if project_chat_enabled { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn share_text_review_sheet_match_dart() {
        // Attachment branch only for trimmed-empty text with attachments;
        // empty without attachments and non-empty with attachments fall
        // through to the plain switch in Dart.
        assert_eq!(strs_prompt_branch_code(true, true), 1);
        assert_eq!(strs_prompt_branch_code(true, false), 0);
        assert_eq!(strs_prompt_branch_code(false, true), 0);
        assert_eq!(strs_prompt_branch_code(false, false), 0);
        // Preview: trimmed-empty shows no_text_shared, else raw sharedText.
        assert_eq!(strs_preview_code(true), 1);
        assert_eq!(strs_preview_code(false), 0);
        // Section gate mirrors List.isNotEmpty; negative counts are
        // unreachable from List.length but stay 0.
        assert_eq!(strs_attachments_section_code(-1), 0);
        assert_eq!(strs_attachments_section_code(0), 0);
        assert_eq!(strs_attachments_section_code(1), 1);
        assert_eq!(strs_attachments_section_code(2), 1);
        assert_eq!(strs_file_icon_code(true), 1);
        assert_eq!(strs_file_icon_code(false), 0);
        assert_eq!(strs_chip_selected_code(true), 1);
        assert_eq!(strs_chip_selected_code(false), 0);
        // Null mode is ignored; non-null applies setState.
        assert_eq!(strs_mode_change_code(true), 0);
        assert_eq!(strs_mode_change_code(false), 1);
        // One code drives both project subtitle and enabled.
        assert_eq!(strs_project_code(true), 1);
        assert_eq!(strs_project_code(false), 0);
    }
}
