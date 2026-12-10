//! Pure decisions from `core/widgets/attachment_audio_preview.dart`.
//! Only flags/codes/counts cross; filename/mime/path/bytes/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn aap_env_notify(changed: bool) -> bool { changed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_extension_use_filename(is_audio: bool) -> bool { is_audio }
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn aap_mime_code(mpeg: bool, wav: bool, ogg: bool, opus: bool, mp4: bool, flac: bool, aac: bool, aiff: bool) -> i64 { if mpeg { 0 } else if wav { 1 } else if ogg { 2 } else if opus { 3 } else if mp4 { 4 } else if flac { 5 } else if aac { 6 } else if aiff { 7 } else { -1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_draft_visible(extension_empty: bool) -> bool { !extension_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_show_name(show_name: bool) -> bool { show_name }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_foreground_init(is_null: bool, is_resumed: bool) -> bool { is_null || is_resumed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_route_current(present: bool, value: bool, ticker: bool) -> bool { (!present || value) && ticker }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_foreground_state(is_resumed: bool) -> bool { is_resumed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_authority_retire(present: bool, value: bool) -> bool { present && !value }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_allowed(foreground: bool, route: bool) -> bool { foreground && route }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_epoch_bump(allowed: bool) -> bool { !allowed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_sync_command(has_session: bool) -> bool { has_session }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_current(mounted: bool, present: bool, value: bool, identical: bool, generation_eq: bool) -> bool { mounted && (!present || value) && identical && generation_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_toggle_admitted(foreground: bool, route: bool, present: bool, value: bool) -> bool { foreground && route && (!present || value) }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_existing_branch(has_existing: bool, failed: bool) -> bool { has_existing && !failed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_replay(has_duration: bool, position_ge: bool) -> bool { has_duration && position_ge }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_toggle_action_code(playing: bool) -> i64 { if playing { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_changed_gate(current: bool, failed: bool) -> bool { current && !failed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_stream_error_gate(current: bool) -> bool { current }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_playing_state(is_playing: bool) -> bool { is_playing }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_completed(is_completed: bool) -> bool { is_completed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_open_proceed(current: bool, ready: bool) -> bool { current && ready }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_cleanup_proceed(current: bool) -> bool { current }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_duration_proceed(current: bool) -> bool { current }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_play_after_load(intent_eq: bool, foreground: bool, route: bool) -> bool { intent_eq && foreground && route }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_command_fail_gate(current: bool) -> bool { current }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_fail_set_state(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_retire_close(has_session: bool) -> bool { has_session }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_validity_changed(changed: bool) -> bool { changed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_did_update_retire(validity: bool, identity: bool, path: bool, extension: bool) -> bool { validity || identity || path || extension }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_failed_visible(failed: bool) -> bool { failed }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_loading_branch(loading: bool) -> bool { loading }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_tooltip_code(failed: bool, playing: bool) -> i64 { if failed { 0 } else if playing { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_icon_code(failed: bool, playing: bool) -> i64 { if failed { 0 } else if playing { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_play_enabled(present: bool, value: bool) -> bool { !present || value }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_seek_value_active(has_duration: bool, positive: bool) -> bool { has_duration && positive }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_seek_enabled(present: bool, value: bool, loading: bool, has_duration: bool, positive: bool, has_session: bool) -> bool { (!present || value) && !loading && has_duration && positive && has_session }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_duration_visible(has_duration: bool) -> bool { has_duration }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_time_seconds(value: i64) -> i64 { value.clamp(0, 359999) }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_time_minutes(seconds: i64) -> i64 { seconds / 60 }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_time_remainder(seconds: i64) -> i64 { seconds % 60 }
#[flutter_rust_bridge::frb(sync)]
pub fn aap_time_pad(remainder: i64) -> bool { remainder < 10 }
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn aap_decisions() {
        assert!(aap_env_notify(true)); assert!(!aap_env_notify(false));
        assert!(aap_extension_use_filename(true)); assert!(!aap_extension_use_filename(false));
        assert_eq!(aap_mime_code(true,false,false,false,false,false,false,false),0); assert_eq!(aap_mime_code(false,true,false,false,false,false,false,false),1); assert_eq!(aap_mime_code(false,false,true,false,false,false,false,false),2); assert_eq!(aap_mime_code(false,false,false,true,false,false,false,false),3); assert_eq!(aap_mime_code(false,false,false,false,true,false,false,false),4); assert_eq!(aap_mime_code(false,false,false,false,false,true,false,false),5); assert_eq!(aap_mime_code(false,false,false,false,false,false,true,false),6); assert_eq!(aap_mime_code(false,false,false,false,false,false,false,true),7); assert_eq!(aap_mime_code(false,false,false,false,false,false,false,false),-1);
        assert!(!aap_draft_visible(true)); assert!(aap_draft_visible(false)); assert!(aap_show_name(true));
        assert!(aap_foreground_init(true,false)); assert!(aap_foreground_init(false,true)); assert!(!aap_foreground_init(false,false));
        assert!(aap_route_current(false,false,true)); assert!(!aap_route_current(false,false,false)); assert!(aap_route_current(true,true,true)); assert!(!aap_route_current(true,false,true));
        assert!(aap_foreground_state(true)); assert!(!aap_foreground_state(false));
        assert!(!aap_authority_retire(false,false)); assert!(aap_authority_retire(true,false)); assert!(!aap_authority_retire(true,true));
        assert!(aap_allowed(true,true)); assert!(!aap_allowed(true,false)); assert!(aap_epoch_bump(false)); assert!(!aap_epoch_bump(true)); assert!(aap_sync_command(true));
        assert!(aap_current(true,false,false,true,true)); assert!(!aap_current(true,true,false,true,true)); assert!(!aap_current(false,false,true,true,true)); assert!(!aap_current(true,false,true,false,true)); assert!(!aap_current(true,false,true,true,false));
        assert!(aap_toggle_admitted(true,true,false,false)); assert!(!aap_toggle_admitted(false,true,false,true)); assert!(!aap_toggle_admitted(true,false,false,true)); assert!(!aap_toggle_admitted(true,true,true,false));
        assert!(aap_existing_branch(true,false)); assert!(!aap_existing_branch(true,true)); assert!(!aap_existing_branch(false,false));
        assert!(aap_replay(true,true)); assert!(!aap_replay(false,true)); assert!(!aap_replay(true,false));
        assert_eq!(aap_toggle_action_code(true),0); assert_eq!(aap_toggle_action_code(false),1);
        assert!(aap_changed_gate(true,false)); assert!(!aap_changed_gate(true,true)); assert!(aap_stream_error_gate(true));
        assert!(aap_playing_state(true)); assert!(aap_completed(true)); assert!(!aap_completed(false));
        assert!(aap_open_proceed(true,true)); assert!(!aap_open_proceed(true,false)); assert!(!aap_open_proceed(false,true));
        assert!(aap_cleanup_proceed(true)); assert!(!aap_duration_proceed(false));
        assert!(aap_play_after_load(true,true,true)); assert!(!aap_play_after_load(false,true,true)); assert!(!aap_play_after_load(true,false,true));
        assert!(aap_command_fail_gate(true)); assert!(aap_fail_set_state(true)); assert!(aap_retire_close(true)); assert!(aap_validity_changed(true));
        assert!(aap_did_update_retire(false,true,false,false)); assert!(!aap_did_update_retire(false,false,false,false));
        assert!(aap_failed_visible(true)); assert!(aap_loading_branch(true));
        assert_eq!(aap_tooltip_code(true,true),0); assert_eq!(aap_tooltip_code(false,true),1); assert_eq!(aap_tooltip_code(false,false),2);
        assert_eq!(aap_icon_code(true,true),0); assert_eq!(aap_icon_code(false,true),1); assert_eq!(aap_icon_code(false,false),2);
        assert!(aap_play_enabled(false,false)); assert!(!aap_play_enabled(true,false));
        assert!(aap_seek_value_active(true,true)); assert!(!aap_seek_value_active(true,false));
        assert!(aap_seek_enabled(false,false,false,true,true,true)); assert!(!aap_seek_enabled(true,false,false,true,true,true)); assert!(!aap_seek_enabled(false,true,true,true,true,true)); assert!(!aap_seek_enabled(false,true,false,false,true,true)); assert!(!aap_seek_enabled(false,true,false,true,false,true)); assert!(!aap_seek_enabled(false,true,false,true,true,false));
        assert!(aap_duration_visible(true)); assert_eq!(aap_time_seconds(-5),0); assert_eq!(aap_time_seconds(999999),359999); assert_eq!(aap_time_seconds(61),61);
        assert_eq!(aap_time_minutes(61),1); assert_eq!(aap_time_remainder(61),1); assert!(aap_time_pad(9)); assert!(!aap_time_pad(10));
    }
}
