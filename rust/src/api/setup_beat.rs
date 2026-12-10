//! Pure decisions from `core/render/setup_beat.dart`.
//! Only flags/codes/counts cross; id/name/question/options/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn sb_parse_gate_code(request_id_empty: bool, beat_present: bool) -> i64 { if request_id_empty { 0 } else if !beat_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_card_map_code(card_is_map: bool) -> i64 { if card_is_map { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_strings_list_code(value_is_list: bool) -> i64 { if value_is_list { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_string_keep(is_string: bool, trim_nonempty: bool) -> bool { is_string && trim_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_options_list_code(raw_is_list: bool) -> i64 { if raw_is_list { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_option_skip(is_map: bool) -> bool { !is_map }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_option_keep(id_is_string: bool, id_nonempty: bool) -> bool { id_is_string && id_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_option_label_fallback(label_is_string: bool, label_nonempty: bool) -> bool { !(label_is_string && label_nonempty) }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_question_fallback(question_is_null: bool) -> bool { question_is_null }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_tool_call_keep(is_string: bool, nonempty: bool) -> bool { is_string && nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_suggested_keep(beat_code: i64, is_string: bool) -> bool { beat_code == 0 && is_string }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_names_source_code(beat_code: i64) -> i64 { match beat_code { 4 => 0, 3 => 1, _ => 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_answerable(beat_code: i64, options_nonempty: bool) -> bool { match beat_code { 0 => true, 2 | 5 | 6 => options_nonempty, _ => false } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_answer_shape_code(beat_code: i64) -> i64 { match beat_code { 2 => 0, 5 => 1, _ => 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_request_changed(changed: bool) -> bool { changed }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_send_blocked(sending: bool) -> bool { sending }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_send_apply(mounted: bool, request_id_eq: bool) -> bool { mounted && request_id_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_send_error_code(outcome_code: i64) -> i64 { match outcome_code { 0 => 0, 1 => 1, _ => 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_body_code(beat_code: i64) -> i64 { match beat_code { 0 => 0, 2 | 5 | 6 => 1, _ => 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_suggested_shown(present: bool, nonempty: bool) -> bool { present && nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_suggested_enabled(sending: bool) -> bool { !sending }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_name_field_enabled(sending: bool) -> bool { !sending }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_name_submit_proceed(trim_nonempty: bool) -> bool { trim_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_name_continue_enabled(sending: bool, typed_empty: bool) -> bool { !sending && !typed_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_option_enabled(sending: bool) -> bool { !sending }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_names_shown(names_nonempty: bool) -> bool { names_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_question_shown(question_nonempty: bool) -> bool { question_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_error_shown(error_present: bool) -> bool { error_present }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_close_enabled(sending: bool) -> bool { !sending }
#[flutter_rust_bridge::frb(sync)]
pub fn sb_close_label_code(answerable: bool) -> i64 { if answerable { 1 } else { 0 } }
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn sb_decisions() {
        assert_eq!(sb_parse_gate_code(true, true), 0); assert_eq!(sb_parse_gate_code(false, false), 1); assert_eq!(sb_parse_gate_code(false, true), 2);
        assert_eq!(sb_card_map_code(true), 1); assert_eq!(sb_card_map_code(false), 0);
        assert_eq!(sb_strings_list_code(true), 1); assert_eq!(sb_strings_list_code(false), 0);
        assert!(sb_string_keep(true, true)); assert!(!sb_string_keep(true, false)); assert!(!sb_string_keep(false, true));
        assert_eq!(sb_options_list_code(true), 1); assert_eq!(sb_options_list_code(false), 0);
        assert!(sb_option_skip(false)); assert!(!sb_option_skip(true));
        assert!(sb_option_keep(true, true)); assert!(!sb_option_keep(true, false)); assert!(!sb_option_keep(false, true));
        assert!(!sb_option_label_fallback(true, true)); assert!(sb_option_label_fallback(true, false)); assert!(sb_option_label_fallback(false, false));
        assert!(sb_question_fallback(true)); assert!(!sb_question_fallback(false));
        assert!(sb_tool_call_keep(true, true)); assert!(!sb_tool_call_keep(true, false)); assert!(!sb_tool_call_keep(false, true));
        assert!(sb_suggested_keep(0, true)); assert!(!sb_suggested_keep(0, false)); assert!(!sb_suggested_keep(3, true));
        assert_eq!(sb_names_source_code(4), 0); assert_eq!(sb_names_source_code(3), 1); assert_eq!(sb_names_source_code(0), 2);
        assert!(sb_answerable(0, false)); assert!(sb_answerable(2, true)); assert!(!sb_answerable(5, false)); assert!(sb_answerable(6, true)); assert!(!sb_answerable(1, true)); assert!(!sb_answerable(3, true)); assert!(!sb_answerable(4, true));
        assert_eq!(sb_answer_shape_code(2), 0); assert_eq!(sb_answer_shape_code(5), 1); assert_eq!(sb_answer_shape_code(6), 2); assert_eq!(sb_answer_shape_code(0), 2);
        assert!(sb_request_changed(true)); assert!(!sb_request_changed(false));
        assert!(sb_send_blocked(true)); assert!(!sb_send_blocked(false));
        assert!(sb_send_apply(true, true)); assert!(!sb_send_apply(false, true)); assert!(!sb_send_apply(true, false));
        assert_eq!(sb_send_error_code(0), 0); assert_eq!(sb_send_error_code(1), 1); assert_eq!(sb_send_error_code(2), 2);
        assert_eq!(sb_body_code(0), 0); assert_eq!(sb_body_code(2), 1); assert_eq!(sb_body_code(5), 1); assert_eq!(sb_body_code(6), 1); assert_eq!(sb_body_code(1), 2); assert_eq!(sb_body_code(3), 2); assert_eq!(sb_body_code(4), 2);
        assert!(sb_suggested_shown(true, true)); assert!(!sb_suggested_shown(true, false)); assert!(!sb_suggested_shown(false, false));
        assert!(sb_suggested_enabled(false)); assert!(!sb_suggested_enabled(true));
        assert!(sb_name_field_enabled(false)); assert!(!sb_name_field_enabled(true));
        assert!(sb_name_submit_proceed(true)); assert!(!sb_name_submit_proceed(false));
        assert!(sb_name_continue_enabled(false, false)); assert!(!sb_name_continue_enabled(true, false)); assert!(!sb_name_continue_enabled(false, true));
        assert!(sb_option_enabled(false)); assert!(!sb_option_enabled(true));
        assert!(sb_names_shown(true)); assert!(!sb_names_shown(false));
        assert!(sb_question_shown(true)); assert!(!sb_question_shown(false));
        assert!(sb_error_shown(true)); assert!(!sb_error_shown(false));
        assert!(sb_close_enabled(false)); assert!(!sb_close_enabled(true));
        assert_eq!(sb_close_label_code(true), 1); assert_eq!(sb_close_label_code(false), 0);
    }
}
