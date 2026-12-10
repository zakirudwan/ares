//! Pure decisions from `core/widgets/composer_reference_assist.dart`.
//! Only flags/codes/counts cross; text/query/id/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn cra_scope_changed(changed: bool) -> bool { changed }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_controller_changed(changed: bool) -> bool { changed }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_cache_evict(length: i64, limit: i64) -> bool { length > limit }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_caret_clamped(valid: bool, extent: i64, length: i64) -> i64 { if valid { extent.clamp(0, length) } else { length } }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_emoji_trigger(at_present: bool) -> bool { !at_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_references_code(at_present: bool, cache_present: bool) -> i64 { if !at_present { 0 } else if cache_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_emoji_hits_shown(emoji_present: bool) -> bool { emoji_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_slash_lookup(slash_present: bool) -> bool { slash_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_arguments_apply_code(slash_present: bool, cached_present: bool, line_eq: bool) -> i64 { if !slash_present { 0 } else if cached_present { 1 } else if !line_eq { 2 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_notify(notify: bool) -> bool { notify }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_need_path(at_present: bool, complete_present: bool, cache_contains: bool) -> bool { at_present && complete_present && !cache_contains }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_need_slash(slash_present: bool, complete_present: bool, cached_present: bool) -> bool { slash_present && complete_present && !cached_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_need_any(need_path: bool, need_slash: bool) -> bool { need_path || need_slash }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_run_proceed(mounted: bool, generation_eq: bool) -> bool { mounted && generation_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_path_rows_code(rows_empty: bool) -> i64 { if rows_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_path_error_code() -> i64 { 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_slash_error_code() -> i64 { 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_added_count(next_len: i64, text_len: i64, end: i64, start: i64) -> i64 { next_len - (text_len - (end - start)) }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_clamp_count(value: i64, low: i64, high: i64) -> i64 { value.clamp(low, high) }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_argument_query_valid(starts_slash: bool, contains_space: bool, contains_newline: bool) -> bool { starts_slash && contains_space && !contains_newline }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_build_shrink(chips_empty: bool, refs_empty: bool, emoji_empty: bool, args_empty: bool) -> bool { chips_empty && refs_empty && emoji_empty && args_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_build_caret(valid: bool, extent: i64, length: i64) -> i64 { if valid { extent } else { length } }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_chips_shown(nonempty: bool) -> bool { nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_references_shown(nonempty: bool, at_present: bool) -> bool { nonempty && at_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_emoji_shown(nonempty: bool, emoji_present: bool) -> bool { nonempty && emoji_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_arguments_shown(nonempty: bool) -> bool { nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_argument_meta_shown(label_eq_text: bool) -> bool { !label_eq_text }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_replace_proceed(end_eq_caret: bool, substring_eq: bool) -> bool { end_eq_caret && substring_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_chip_action_code(is_copy: bool, is_remove: bool) -> i64 { if is_copy { 1 } else if is_remove { 2 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_rows_take(count: i64) -> i64 { count.min(8) }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_subtitle_shown(nonempty: bool) -> bool { nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn cra_shift_count(line_len: i64, trimmed_len: i64) -> i64 { line_len - trimmed_len }
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cra_decisions() {
        assert!(cra_scope_changed(true)); assert!(!cra_scope_changed(false));
        assert!(cra_controller_changed(true)); assert!(!cra_controller_changed(false));
        assert!(!cra_cache_evict(64,64)); assert!(cra_cache_evict(65,64));
        assert_eq!(cra_caret_clamped(true,5,10),5); assert_eq!(cra_caret_clamped(true,15,10),10); assert_eq!(cra_caret_clamped(true,-1,10),0); assert_eq!(cra_caret_clamped(false,5,10),10);
        assert!(cra_emoji_trigger(false)); assert!(!cra_emoji_trigger(true));
        assert_eq!(cra_references_code(false,true),0); assert_eq!(cra_references_code(true,true),1); assert_eq!(cra_references_code(true,false),2);
        assert!(cra_emoji_hits_shown(true)); assert!(!cra_emoji_hits_shown(false));
        assert!(cra_slash_lookup(true)); assert!(!cra_slash_lookup(false));
        assert_eq!(cra_arguments_apply_code(false,true,true),0); assert_eq!(cra_arguments_apply_code(true,true,false),1); assert_eq!(cra_arguments_apply_code(true,false,false),2); assert_eq!(cra_arguments_apply_code(true,false,true),3);
        assert!(cra_notify(true)); assert!(!cra_notify(false));
        assert!(cra_need_path(true,true,false)); assert!(!cra_need_path(false,true,false)); assert!(!cra_need_path(true,false,false)); assert!(!cra_need_path(true,true,true));
        assert!(cra_need_slash(true,true,false)); assert!(!cra_need_slash(false,true,false)); assert!(!cra_need_slash(true,false,false)); assert!(!cra_need_slash(true,true,true));
        assert!(cra_need_any(true,false)); assert!(cra_need_any(false,true)); assert!(!cra_need_any(false,false));
        assert!(cra_run_proceed(true,true)); assert!(!cra_run_proceed(false,true)); assert!(!cra_run_proceed(true,false));
        assert_eq!(cra_path_rows_code(true),0); assert_eq!(cra_path_rows_code(false),1);
        assert_eq!(cra_path_error_code(),0); assert_eq!(cra_slash_error_code(),0);
        assert_eq!(cra_added_count(10,8,5,2),5); assert_eq!(cra_added_count(3,8,5,2),-2);
        assert_eq!(cra_clamp_count(5,0,10),5); assert_eq!(cra_clamp_count(-1,0,10),0); assert_eq!(cra_clamp_count(11,0,10),10);
        assert!(cra_argument_query_valid(true,true,false)); assert!(!cra_argument_query_valid(false,true,false)); assert!(!cra_argument_query_valid(true,false,false)); assert!(!cra_argument_query_valid(true,true,true));
        assert!(cra_build_shrink(true,true,true,true)); assert!(!cra_build_shrink(false,true,true,true)); assert!(!cra_build_shrink(true,false,true,true)); assert!(!cra_build_shrink(true,true,false,true)); assert!(!cra_build_shrink(true,true,true,false));
        assert_eq!(cra_build_caret(true,15,10),15); assert_eq!(cra_build_caret(false,15,10),10);
        assert!(cra_chips_shown(true)); assert!(!cra_chips_shown(false));
        assert!(cra_references_shown(true,true)); assert!(!cra_references_shown(false,true)); assert!(!cra_references_shown(true,false));
        assert!(cra_emoji_shown(true,true)); assert!(!cra_emoji_shown(false,true)); assert!(!cra_emoji_shown(true,false));
        assert!(cra_arguments_shown(true)); assert!(!cra_arguments_shown(false));
        assert!(cra_argument_meta_shown(false)); assert!(!cra_argument_meta_shown(true));
        assert!(cra_replace_proceed(true,true)); assert!(!cra_replace_proceed(false,true)); assert!(!cra_replace_proceed(true,false));
        assert_eq!(cra_chip_action_code(true,false),1); assert_eq!(cra_chip_action_code(false,true),2); assert_eq!(cra_chip_action_code(false,false),0);
        assert_eq!(cra_rows_take(3),3); assert_eq!(cra_rows_take(8),8); assert_eq!(cra_rows_take(20),8); assert_eq!(cra_rows_take(-1),-1);
        assert!(cra_subtitle_shown(true)); assert!(!cra_subtitle_shown(false));
        assert_eq!(cra_shift_count(10,7),3); assert_eq!(cra_shift_count(5,5),0);
    }
}
