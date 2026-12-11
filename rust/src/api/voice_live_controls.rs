//! Pure decisions from `core/widgets/voice_live_controls.dart`.
//! Only flags/codes/counts cross; text/l10n/reason/callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn vlc_state_label_code(muted: bool, is_listening: bool, is_speaking: bool, is_thinking: bool) -> i64 {
    if muted && is_listening { 0 } else if is_speaking { 1 } else if is_thinking { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_ended_notice_code(silent: bool, connection_lost: bool, closed_or_empty: bool) -> i64 {
    if silent { 0 } else if connection_lost { 1 } else if closed_or_empty { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_live_code(is_live: bool) -> i64 { if is_live { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_optional_text_code(has_text: bool) -> i64 { if has_text { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_sheet_height_code(cap_below_200: bool) -> i64 { if cap_below_200 { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_panel_visible_code(has_status: bool) -> i64 { if has_status { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_busy_code(disabled: bool, saving: bool) -> i64 { if disabled || saving { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_fallback_notice_code(fell_back: bool) -> i64 { if fell_back { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_engine_selected_code(row_is_live: bool, is_chained: bool, is_live: bool) -> i64 {
    if if row_is_live { is_live } else { is_chained } { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_row_enabled_code(busy: bool, row_is_live: bool, live_available: bool) -> i64 {
    if !busy && (!row_is_live || live_available) { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_live_subtitle_code(live_available: bool) -> i64 { if live_available { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_radio_style_code(selected: bool, enabled: bool) -> i64 {
    match (selected, enabled) { (true, true) => 0, (true, false) => 1, (false, true) => 2, (false, false) => 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_state_icon_code(muted: bool, is_listening: bool, is_thinking: bool, is_speaking: bool) -> i64 {
    // Idle and listening share the muted/graphic-eq branch in Dart.
    let _ = is_listening;
    if is_speaking { 0 } else if is_thinking { 1 } else if muted { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_compact_label_code(compact: bool) -> i64 { if compact { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn vlc_mute_code(muted: bool) -> i64 { if muted { 1 } else { 0 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn voice_live_controls_match_dart() {
        // Label: muted only while listening; idle falls to listening label.
        assert_eq!(vlc_state_label_code(true, true, false, false), 0);
        assert_eq!(vlc_state_label_code(true, false, false, false), 3);
        assert_eq!(vlc_state_label_code(true, false, true, false), 1);
        assert_eq!(vlc_state_label_code(false, false, false, true), 2);
        assert_eq!(vlc_state_label_code(false, true, false, false), 3);
        assert_eq!(vlc_ended_notice_code(true, false, false), 0);
        assert_eq!(vlc_ended_notice_code(false, true, false), 1);
        assert_eq!(vlc_ended_notice_code(false, false, true), 2);
        assert_eq!(vlc_ended_notice_code(false, false, false), 3);
        assert_eq!(vlc_live_code(true), 1);
        assert_eq!(vlc_live_code(false), 0);
        assert_eq!(vlc_optional_text_code(true), 1);
        assert_eq!(vlc_optional_text_code(false), 0);
        assert_eq!(vlc_sheet_height_code(true), 0);
        assert_eq!(vlc_sheet_height_code(false), 1);
        assert_eq!(vlc_panel_visible_code(true), 1);
        assert_eq!(vlc_panel_visible_code(false), 0);
        assert_eq!(vlc_busy_code(true, false), 1);
        assert_eq!(vlc_busy_code(false, true), 1);
        assert_eq!(vlc_busy_code(false, false), 0);
        assert_eq!(vlc_fallback_notice_code(true), 1);
        assert_eq!(vlc_fallback_notice_code(false), 0);
        // Unknown effective mode selects neither row.
        assert_eq!(vlc_engine_selected_code(false, true, false), 1);
        assert_eq!(vlc_engine_selected_code(true, false, true), 1);
        assert_eq!(vlc_engine_selected_code(false, false, false), 0);
        assert_eq!(vlc_engine_selected_code(true, false, false), 0);
        assert_eq!(vlc_row_enabled_code(false, false, false), 1);
        assert_eq!(vlc_row_enabled_code(false, true, true), 1);
        assert_eq!(vlc_row_enabled_code(false, true, false), 0);
        assert_eq!(vlc_row_enabled_code(true, false, true), 0);
        assert_eq!(vlc_live_subtitle_code(true), 0);
        assert_eq!(vlc_live_subtitle_code(false), 1);
        assert_eq!(vlc_radio_style_code(true, true), 0);
        assert_eq!(vlc_radio_style_code(true, false), 1);
        assert_eq!(vlc_radio_style_code(false, true), 2);
        assert_eq!(vlc_radio_style_code(false, false), 3);
        // Icon: muted mic_off for listening and idle, ignored speaking/thinking.
        assert_eq!(vlc_state_icon_code(true, false, false, true), 0);
        assert_eq!(vlc_state_icon_code(true, false, true, false), 1);
        assert_eq!(vlc_state_icon_code(true, true, false, false), 2);
        assert_eq!(vlc_state_icon_code(true, false, false, false), 2);
        assert_eq!(vlc_state_icon_code(false, true, false, false), 3);
        assert_eq!(vlc_compact_label_code(true), 0);
        assert_eq!(vlc_compact_label_code(false), 1);
        assert_eq!(vlc_mute_code(true), 1);
        assert_eq!(vlc_mute_code(false), 0);
    }
}
