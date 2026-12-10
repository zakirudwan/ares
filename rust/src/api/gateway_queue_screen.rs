//! Pure decisions from `core/screens/gateway_queue_screen.dart`. Only flags
//! and codes cross; ids, prompt text, request ids, labels and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn gqs_alive(mounted: bool, closed: bool) -> bool { mounted && !closed }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_account_retire(current: bool) -> bool { !current }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_account_state_shown(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_read_blocked(alive: bool) -> bool { !alive }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_read_defer(reading: bool, writing: bool) -> bool { reading || writing }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_bind_needed(present: bool, current: bool) -> bool { !present || !current }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_unsupported(session_authority: bool) -> bool { !session_authority }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_watch_disconnected(current: bool) -> bool { !current }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_publish_snapshot(again: bool) -> bool { !again }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_read_loop(again: bool, alive: bool) -> bool { again && alive }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_apply_result(alive: bool) -> bool { alive }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_perform_blocked(alive: bool, writing: bool, reading: bool) -> bool { !alive || writing || reading }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_perform_result(ok: bool, alive: bool) -> bool { ok && alive }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_save_blocked(queue_present: bool, text_empty: bool) -> bool { !queue_present || text_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_save_post_blocked(ok: bool, request_same: bool) -> bool { !ok || !request_same }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_admitted_notify(editing: bool) -> bool { !editing }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_finish_edit_branch(editing: bool) -> bool { editing }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_confirm_discard(unknown: bool) -> bool { unknown }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_confirm_proceed(yes: bool, alive: bool) -> bool { yes && alive }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_busy(reading: bool, writing: bool, closed: bool) -> bool { reading || writing || closed }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_retire_on_pop(popped: bool) -> bool { popped }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_refresh_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_reading_shown(reading: bool) -> bool { reading }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_message_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_queue_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_paused_shown(paused: bool) -> bool { paused }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_empty_shown(entries_empty: bool) -> bool { entries_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_unknown_shown(unknown: bool) -> bool { unknown }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_row_action_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_queued_shown(queued: bool) -> bool { queued }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_replace_shown(has_replace: bool) -> bool { has_replace }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_save_enabled(busy: bool, queue_present: bool) -> bool { !(busy || !queue_present) }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_edit_enabled(busy: bool, editing_present: bool) -> bool { !(busy || editing_present) }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_steer_shown(has_steer: bool) -> bool { has_steer }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_editor_shown(closed: bool) -> bool { !closed }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_cancel_shown(editing_present: bool) -> bool { editing_present }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_cancel_enabled(writing: bool) -> bool { !writing }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_save_action_code(editing: bool) -> i64 { if editing { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_confirm_action_code(discard: bool) -> i64 { if discard { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_editor_label_code(editing: bool) -> i64 { if editing { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gqs_save_label_code(editing: bool) -> i64 { if editing { 1 } else { 0 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn gateway_queue_screen_decisions() {
        assert!(gqs_alive(true, false)); assert!(!gqs_alive(true, true)); assert!(!gqs_alive(false, false));
        assert!(gqs_account_retire(false)); assert!(!gqs_account_retire(true));
        assert!(gqs_account_state_shown(true)); assert!(!gqs_account_state_shown(false));
        assert!(gqs_read_blocked(false)); assert!(!gqs_read_blocked(true));
        assert!(gqs_read_defer(true, false)); assert!(gqs_read_defer(false, true)); assert!(!gqs_read_defer(false, false));
        assert!(gqs_bind_needed(false, false)); assert!(gqs_bind_needed(true, false)); assert!(!gqs_bind_needed(true, true));
        assert!(gqs_unsupported(false)); assert!(!gqs_unsupported(true));
        assert!(gqs_watch_disconnected(false)); assert!(!gqs_watch_disconnected(true));
        assert!(gqs_publish_snapshot(false)); assert!(!gqs_publish_snapshot(true));
        assert!(gqs_read_loop(true, true)); assert!(!gqs_read_loop(true, false)); assert!(!gqs_read_loop(false, true));
        assert!(gqs_apply_result(true)); assert!(!gqs_apply_result(false));
        assert!(gqs_perform_blocked(false, false, false)); assert!(gqs_perform_blocked(true, true, false)); assert!(gqs_perform_blocked(true, false, true)); assert!(!gqs_perform_blocked(true, false, false));
        assert!(gqs_perform_result(true, true)); assert!(!gqs_perform_result(true, false)); assert!(!gqs_perform_result(false, true));
        assert!(gqs_save_blocked(false, false)); assert!(gqs_save_blocked(true, true)); assert!(!gqs_save_blocked(true, false));
        assert!(gqs_save_post_blocked(false, true)); assert!(gqs_save_post_blocked(true, false)); assert!(!gqs_save_post_blocked(true, true));
        assert!(gqs_admitted_notify(false)); assert!(!gqs_admitted_notify(true));
        assert!(gqs_finish_edit_branch(true)); assert!(!gqs_finish_edit_branch(false));
        assert!(gqs_confirm_discard(true)); assert!(!gqs_confirm_discard(false));
        assert!(gqs_confirm_proceed(true, true)); assert!(!gqs_confirm_proceed(false, true)); assert!(!gqs_confirm_proceed(true, false));
        assert!(gqs_busy(true, false, false)); assert!(gqs_busy(false, true, false)); assert!(gqs_busy(false, false, true)); assert!(!gqs_busy(false, false, false));
        assert!(gqs_retire_on_pop(true)); assert!(!gqs_retire_on_pop(false));
        assert!(gqs_refresh_enabled(false)); assert!(!gqs_refresh_enabled(true));
        assert!(gqs_reading_shown(true)); assert!(!gqs_reading_shown(false));
        assert!(gqs_message_shown(true)); assert!(!gqs_message_shown(false));
        assert!(gqs_queue_shown(true)); assert!(!gqs_queue_shown(false));
        assert!(gqs_paused_shown(true)); assert!(!gqs_paused_shown(false));
        assert!(gqs_empty_shown(true)); assert!(!gqs_empty_shown(false));
        assert!(gqs_unknown_shown(true)); assert!(!gqs_unknown_shown(false));
        assert!(gqs_row_action_enabled(false)); assert!(!gqs_row_action_enabled(true));
        assert!(gqs_queued_shown(true)); assert!(!gqs_queued_shown(false));
        assert!(gqs_replace_shown(true)); assert!(!gqs_replace_shown(false));
        assert!(gqs_save_enabled(false, true)); assert!(!gqs_save_enabled(true, true)); assert!(!gqs_save_enabled(false, false));
        assert!(gqs_edit_enabled(false, false)); assert!(!gqs_edit_enabled(true, false)); assert!(!gqs_edit_enabled(false, true));
        assert!(gqs_steer_shown(true)); assert!(!gqs_steer_shown(false));
        assert!(gqs_editor_shown(false)); assert!(!gqs_editor_shown(true));
        assert!(gqs_cancel_shown(true)); assert!(!gqs_cancel_shown(false));
        assert!(gqs_cancel_enabled(false)); assert!(!gqs_cancel_enabled(true));
        assert_eq!(gqs_save_action_code(false), 0); assert_eq!(gqs_save_action_code(true), 1);
        assert_eq!(gqs_confirm_action_code(false), 0); assert_eq!(gqs_confirm_action_code(true), 1);
        assert_eq!(gqs_editor_label_code(false), 0); assert_eq!(gqs_editor_label_code(true), 1);
        assert_eq!(gqs_save_label_code(false), 0); assert_eq!(gqs_save_label_code(true), 1);
    }
}
