//! Pure decisions from `core/widgets/gateway_clarify_dialog.dart`.
//! Only flags/codes/counts cross; question/choices/answer/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn gcd_answer_route(multi: bool, custom_nonempty: bool, has_selected: bool) -> i64 {
    if multi { 3 } else if custom_nonempty { 0 } else if has_selected { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_select_route(submitting: bool, multi: bool, add_succeeded: bool) -> i64 {
    if submitting { 0 } else if multi { if add_succeeded { 2 } else { 1 } } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_respond_route(submitting: bool) -> i64 { if submitting { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_close_route(mounted: bool, can_close: bool) -> i64 {
    if mounted && can_close { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_pop_route(is_current: bool) -> i64 { if is_current { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_error_route(mounted: bool) -> i64 { if mounted { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_hint_code(multi: bool) -> i64 { if multi { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_selected_code(multi: bool, in_set: bool, is_selected_index: bool) -> i64 {
    if if multi { in_set } else { is_selected_index } { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_icon_code(multi: bool, selected: bool) -> i64 {
    match (multi, selected) { (true, true) => 0, (true, false) => 1, (false, true) => 2, (false, false) => 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_enabled_code(submitting: bool) -> i64 { if submitting { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_gap_count(has_choices: bool) -> i64 { if has_choices { 8 } else { 16 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_autofocus_code(has_choices: bool) -> i64 { if has_choices { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_label_code(has_choices: bool) -> i64 { if has_choices { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_error_visible_code(has_error: bool) -> i64 { if has_error { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_continue_enabled_code(submitting: bool, answer_empty: bool) -> i64 {
    if submitting || answer_empty { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_continue_child_code(submitting: bool) -> i64 { if submitting { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_other_changed_route(multi: bool, value_nonempty: bool) -> i64 {
    if !multi && value_nonempty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_submit_route(answer_nonempty: bool) -> i64 { if answer_nonempty { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_content_max_width_count() -> i64 { 560 }
#[flutter_rust_bridge::frb(sync)]
pub fn gcd_content_max_height_count() -> i64 { 620 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn gateway_clarify_dialog_match_dart() {
        assert_eq!(gcd_answer_route(false, true, true), 0);
        assert_eq!(gcd_answer_route(false, false, true), 1);
        assert_eq!(gcd_answer_route(false, false, false), 2);
        assert_eq!(gcd_answer_route(true, true, false), 3);
        assert_eq!(gcd_select_route(true, true, true), 0);
        assert_eq!(gcd_select_route(false, true, false), 1);
        assert_eq!(gcd_select_route(false, true, true), 2);
        assert_eq!(gcd_select_route(false, false, false), 3);
        assert_eq!(gcd_respond_route(true), 0);
        assert_eq!(gcd_respond_route(false), 1);
        assert_eq!(gcd_close_route(true, true), 1);
        assert_eq!(gcd_close_route(false, true), 0);
        assert_eq!(gcd_close_route(true, false), 0);
        assert_eq!(gcd_pop_route(true), 1);
        assert_eq!(gcd_pop_route(false), 2);
        assert_eq!(gcd_error_route(true), 1);
        assert_eq!(gcd_error_route(false), 0);
        assert_eq!(gcd_hint_code(true), 1);
        assert_eq!(gcd_hint_code(false), 0);
        assert_eq!(gcd_selected_code(true, true, false), 1);
        assert_eq!(gcd_selected_code(false, true, false), 0);
        assert_eq!(gcd_icon_code(true, true), 0);
        assert_eq!(gcd_icon_code(true, false), 1);
        assert_eq!(gcd_icon_code(false, true), 2);
        assert_eq!(gcd_icon_code(false, false), 3);
        assert_eq!(gcd_enabled_code(true), 0);
        assert_eq!(gcd_enabled_code(false), 1);
        assert_eq!(gcd_gap_count(true), 8);
        assert_eq!(gcd_gap_count(false), 16);
        assert_eq!(gcd_autofocus_code(true), 0);
        assert_eq!(gcd_autofocus_code(false), 1);
        assert_eq!(gcd_label_code(true), 1);
        assert_eq!(gcd_label_code(false), 0);
        assert_eq!(gcd_error_visible_code(true), 1);
        assert_eq!(gcd_error_visible_code(false), 0);
        assert_eq!(gcd_continue_enabled_code(false, false), 1);
        assert_eq!(gcd_continue_enabled_code(true, false), 0);
        assert_eq!(gcd_continue_enabled_code(false, true), 0);
        assert_eq!(gcd_continue_child_code(true), 1);
        assert_eq!(gcd_continue_child_code(false), 0);
        assert_eq!(gcd_other_changed_route(false, true), 1);
        assert_eq!(gcd_other_changed_route(true, true), 0);
        assert_eq!(gcd_submit_route(true), 1);
        assert_eq!(gcd_submit_route(false), 0);
        assert_eq!(gcd_content_max_width_count(), 560);
        assert_eq!(gcd_content_max_height_count(), 620);
    }
}
