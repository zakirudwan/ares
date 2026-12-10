//! Pure decisions from `core/widgets/attachment_video_preview.dart`.
//! Only flags/codes/counts cross; bytes, extension, scope/source, l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn avp_foreground_init(lifecycle_is_null: bool, resumed: bool) -> bool { lifecycle_is_null || resumed }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_route_current(route_present: bool, route_value: bool) -> bool { if route_present { route_value } else { true } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_restart_needed(bytes_identical: bool, extension_equal: bool, store_identical: bool) -> bool { !bytes_identical || !extension_equal || !store_identical }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_playback_allowed(foreground: bool, route_current: bool) -> bool { foreground && route_current }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_current(mounted: bool, generation_equal: bool, session_identical: bool) -> bool { mounted && generation_equal && session_identical }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_open_stale(current: bool) -> bool { !current }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_open_not_ready(ready: bool) -> bool { !ready }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_memory_available(scope_present: bool, scope_empty: bool, source_present: bool, source_empty: bool) -> bool { scope_present && !scope_empty && source_present && !source_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_restore_blocked(chat_present: bool) -> bool { !chat_present }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_speed_apply(speed_is_one: bool) -> bool { !speed_is_one }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_seek_restore(position_positive: bool, position_before_duration: bool) -> bool { position_positive && position_before_duration }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_remember_allowed(chat_present: bool, controller_present: bool, initialized: bool) -> bool { chat_present && controller_present && initialized }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_speed_accepted(valid: bool) -> bool { valid }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_speed_remember_chat(chat_present: bool) -> bool { chat_present }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_video_changed_blocked(mounted: bool, failed: bool) -> bool { !mounted || failed }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_video_changed_missing(session_present: bool, controller_present: bool) -> bool { !session_present || !controller_present }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_video_error(has_error: bool) -> bool { has_error }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_fail_blocked(current: bool, failed: bool) -> bool { !current || failed }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_retire_cleanup(session_present: bool) -> bool { session_present }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_failed_shown(failed: bool) -> bool { failed }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_loading_shown(loading: bool, session_present: bool, controller_present: bool) -> bool { loading || !session_present || !controller_present }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_aspect_valid(finite: bool, positive: bool) -> bool { finite && positive }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_height_bounded(bounded: bool) -> bool { bounded }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_play_tooltip_code(playing: bool) -> i64 { if playing { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_play_icon_code(playing: bool, completed: bool, position_at_duration: bool) -> i64 { if playing { 0 } else if completed || position_at_duration { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_mute_tooltip_code(volume_zero: bool) -> i64 { if volume_zero { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_mute_action(volume_zero: bool) -> bool { !volume_zero }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_mute_icon_code(volume_zero: bool) -> i64 { if volume_zero { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_slider_value_code(duration_positive: bool) -> i64 { if duration_positive { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_slider_enabled(duration_positive: bool) -> bool { duration_positive }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_speed_selected(equal: bool) -> bool { equal }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_speed_label_code(is_whole: bool) -> i64 { if is_whole { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_timestamp_seconds(seconds: i64) -> i64 { if seconds < 0 { 0 } else { seconds } }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_timestamp_hours(seconds: i64) -> i64 { seconds / 3600 }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_timestamp_minutes(seconds: i64) -> i64 { (seconds / 60) % 60 }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_timestamp_remainder(seconds: i64) -> i64 { seconds % 60 }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_timestamp_has_hours(hours: i64) -> bool { hours > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn avp_timestamp_total_minutes(seconds: i64) -> i64 { seconds / 60 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn avp_decisions() {
        assert!(avp_foreground_init(true, false)); assert!(avp_foreground_init(false, true)); assert!(!avp_foreground_init(false, false));
        assert!(avp_route_current(false, false)); assert!(!avp_route_current(true, false)); assert!(avp_route_current(true, true));
        assert!(avp_restart_needed(false, true, true)); assert!(avp_restart_needed(true, false, true)); assert!(avp_restart_needed(true, true, false)); assert!(!avp_restart_needed(true, true, true));
        assert!(avp_playback_allowed(true, true)); assert!(!avp_playback_allowed(true, false));
        assert!(avp_current(true, true, true)); assert!(!avp_current(true, false, true));
        assert!(avp_open_stale(false)); assert!(!avp_open_stale(true));
        assert!(avp_open_not_ready(false)); assert!(!avp_open_not_ready(true));
        assert!(avp_memory_available(true, false, true, false));
        assert!(!avp_memory_available(true, true, true, false));
        assert!(!avp_memory_available(false, true, true, false));
        assert!(!avp_memory_available(true, false, true, true));
        assert!(avp_restore_blocked(false)); assert!(!avp_restore_blocked(true));
        assert!(avp_speed_apply(false)); assert!(!avp_speed_apply(true));
        assert!(avp_seek_restore(true, true)); assert!(!avp_seek_restore(true, false)); assert!(!avp_seek_restore(false, true));
        assert!(avp_remember_allowed(true, true, true)); assert!(!avp_remember_allowed(true, true, false)); assert!(!avp_remember_allowed(false, true, true));
        assert!(avp_speed_accepted(true)); assert!(avp_speed_remember_chat(true)); assert!(!avp_speed_remember_chat(false));
        assert!(avp_video_changed_blocked(false, false)); assert!(avp_video_changed_blocked(true, true)); assert!(!avp_video_changed_blocked(true, false));
        assert!(avp_video_changed_missing(false, false)); assert!(avp_video_changed_missing(true, false)); assert!(!avp_video_changed_missing(true, true));
        assert!(avp_video_error(true)); assert!(!avp_video_error(false));
        assert!(avp_fail_blocked(false, false)); assert!(avp_fail_blocked(true, true)); assert!(!avp_fail_blocked(true, false));
        assert!(avp_retire_cleanup(true)); assert!(!avp_retire_cleanup(false));
        assert!(avp_failed_shown(true));
        assert!(avp_loading_shown(true, true, true)); assert!(avp_loading_shown(false, false, false)); assert!(avp_loading_shown(false, true, false)); assert!(!avp_loading_shown(false, true, true));
        assert!(avp_aspect_valid(true, true)); assert!(!avp_aspect_valid(true, false)); assert!(!avp_aspect_valid(false, true));
        assert!(avp_height_bounded(true));
        assert_eq!(avp_play_tooltip_code(true), 1); assert_eq!(avp_play_tooltip_code(false), 0);
        assert_eq!(avp_play_icon_code(true, true, true), 0); assert_eq!(avp_play_icon_code(false, true, false), 1);
        assert_eq!(avp_play_icon_code(false, false, true), 1); assert_eq!(avp_play_icon_code(false, false, false), 2);
        assert_eq!(avp_mute_tooltip_code(true), 1); assert_eq!(avp_mute_tooltip_code(false), 0);
        assert!(avp_mute_action(false)); assert!(!avp_mute_action(true));
        assert_eq!(avp_mute_icon_code(true), 1); assert_eq!(avp_mute_icon_code(false), 0);
        assert_eq!(avp_slider_value_code(true), 1); assert_eq!(avp_slider_value_code(false), 0);
        assert!(avp_slider_enabled(true)); assert!(!avp_slider_enabled(false));
        assert!(avp_speed_selected(true));
        assert_eq!(avp_speed_label_code(true), 1); assert_eq!(avp_speed_label_code(false), 0);
        assert_eq!(avp_timestamp_seconds(-5), 0); assert_eq!(avp_timestamp_seconds(65), 65);
        assert_eq!(avp_timestamp_hours(3661), 1); assert_eq!(avp_timestamp_minutes(3661), 1);
        assert_eq!(avp_timestamp_remainder(3661), 1); assert!(avp_timestamp_has_hours(1)); assert!(!avp_timestamp_has_hours(0));
        assert_eq!(avp_timestamp_total_minutes(3661), 61);
    }
}
