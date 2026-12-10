//! Pure decisions from `core/widgets/gateway_wake_controls.dart`. Only flags,
//! codes and counts cross; phrase, notice, session id, capture string, device
//! id/label and server name/error stay Dart. Trim-vs-raw notice emptiness is
//! preserved exactly as the original (label/tooltip trim, detail/rearm raw).

#[flutter_rust_bridge::frb(sync)]
pub fn gwc_label_code(pending: bool, paused: bool, listening: bool) -> i64 {
    if pending { 0 } else if paused { 1 } else if listening { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_phrase_default(phrase_trim_empty: bool) -> bool {
    phrase_trim_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_tooltip_notice_visible(paused: bool, notice_trim_empty: bool) -> bool {
    !paused && !notice_trim_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_notice_subtitle_visible(notice_trim_empty: bool) -> bool {
    !notice_trim_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_active(listening: bool, paused: bool) -> bool {
    listening && !paused
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_offered_visible(offered: bool) -> bool {
    offered
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_toolbar_icon_code(pending: bool, active: bool) -> i64 {
    if pending { 0 } else if active { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_toggle_enabled(pending: bool, paused: bool) -> bool {
    !(pending || paused)
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_switch_value(listening: bool, enabled: bool, paused: bool) -> bool {
    listening || (enabled && paused)
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_notice_after_toggle(ok: bool, was_listening: bool, notice_trim_empty: bool) -> bool {
    !ok && !was_listening && !notice_trim_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_banner_visible(listening: bool, paused: bool, pending: bool) -> bool {
    listening || paused || pending
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_banner_layout_code(keyboard_up: bool) -> i64 {
    if keyboard_up { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_banner_icon_code(pending: bool, paused: bool) -> i64 {
    if pending { 0 } else if paused { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_decoration_color_code(audio_silent: bool) -> i64 {
    if audio_silent { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_decoration_border_code(listening: bool) -> i64 {
    if listening { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_chip_stop_code(pending: bool) -> i64 {
    if pending { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_capture_label_code(uses_client_mic: bool) -> i64 {
    if uses_client_mic { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_detail_code(listening: bool, audio_silent: bool, notice_empty_raw: bool) -> i64 {
    if !listening { 0 } else if audio_silent && !notice_empty_raw { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_detail_lines(worded: bool) -> i64 {
    if worded { 2 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_stop_code(pending: bool, worded: bool) -> i64 {
    if pending { 0 } else if worded { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_capture_choice_code(is_client_alias: bool, is_local: bool) -> i64 {
    if is_client_alias { 1 } else if is_local { 2 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_capture_locked(pending: bool, configurable: bool) -> bool {
    pending || !configurable
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_capture_selected(choice: i64, chip: i64) -> bool {
    choice == chip
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_capture_unavailable_visible(configurable: bool) -> bool {
    !configurable
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_devices_visible(count: i64) -> bool {
    count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_device_initial_code(has_selected: bool, selected_in_devices: bool) -> i64 {
    if has_selected && selected_in_devices { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_server_device_visible(has_server: bool, name_nonempty: bool, error_nonempty: bool) -> bool {
    has_server && (name_nonempty || error_nonempty)
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_server_device_code(error_nonempty: bool) -> i64 {
    if error_nonempty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_rearm_visible(enabled: bool, listening: bool, notice_empty_raw: bool) -> bool {
    enabled || listening || !notice_empty_raw
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_pending_enabled(pending: bool) -> bool {
    !pending
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_subtitle_code(notice_trim_empty: bool) -> i64 {
    if notice_trim_empty { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gwc_switch_icon_code(listening: bool) -> i64 {
    if listening { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn gwc_decisions() {
        assert_eq!(gwc_label_code(true, true, true), 0);
        assert_eq!(gwc_label_code(false, true, true), 1);
        assert_eq!(gwc_label_code(false, false, true), 2);
        assert_eq!(gwc_label_code(false, false, false), 3);
        assert!(gwc_phrase_default(true));
        assert!(gwc_tooltip_notice_visible(false, false));
        assert!(!gwc_tooltip_notice_visible(true, false));
        assert!(gwc_notice_subtitle_visible(false));
        assert!(gwc_active(true, false)); assert!(!gwc_active(true, true));
        assert!(gwc_offered_visible(true));
        assert_eq!(gwc_toolbar_icon_code(true, true), 0);
        assert_eq!(gwc_toolbar_icon_code(false, true), 1);
        assert_eq!(gwc_toolbar_icon_code(false, false), 2);
        assert!(!gwc_toggle_enabled(true, false)); assert!(gwc_toggle_enabled(false, false));
        assert!(gwc_switch_value(false, true, true)); assert!(!gwc_switch_value(false, true, false));
        assert!(gwc_notice_after_toggle(false, false, false));
        assert!(!gwc_notice_after_toggle(false, true, false));
        assert!(gwc_banner_visible(false, false, true)); assert!(!gwc_banner_visible(false, false, false));
        assert_eq!(gwc_banner_layout_code(true), 1); assert_eq!(gwc_banner_layout_code(false), 0);
        assert_eq!(gwc_banner_icon_code(true, true), 0); assert_eq!(gwc_banner_icon_code(false, true), 1); assert_eq!(gwc_banner_icon_code(false, false), 2);
        assert_eq!(gwc_decoration_color_code(true), 1); assert_eq!(gwc_decoration_border_code(false), 0);
        assert_eq!(gwc_chip_stop_code(true), 0); assert_eq!(gwc_capture_label_code(true), 1);
        assert_eq!(gwc_detail_code(false, true, false), 0);
        assert_eq!(gwc_detail_code(true, true, false), 1);
        assert_eq!(gwc_detail_code(true, true, true), 2);
        assert_eq!(gwc_detail_lines(true), 2); assert_eq!(gwc_detail_lines(false), 1);
        assert_eq!(gwc_stop_code(true, true), 0); assert_eq!(gwc_stop_code(false, true), 1); assert_eq!(gwc_stop_code(false, false), 2);
        assert_eq!(gwc_capture_choice_code(true, false), 1); assert_eq!(gwc_capture_choice_code(false, true), 2); assert_eq!(gwc_capture_choice_code(false, false), 0);
        assert!(gwc_capture_locked(false, false)); assert!(gwc_capture_selected(1, 1));
        assert!(gwc_capture_unavailable_visible(false)); assert!(gwc_devices_visible(1)); assert!(!gwc_devices_visible(0));
        assert_eq!(gwc_device_initial_code(true, true), 1); assert_eq!(gwc_device_initial_code(true, false), 0);
        assert!(gwc_server_device_visible(true, false, true)); assert!(!gwc_server_device_visible(false, true, true));
        assert_eq!(gwc_server_device_code(true), 1);
        assert!(gwc_rearm_visible(false, false, false)); assert!(!gwc_rearm_visible(false, false, true));
        assert!(!gwc_pending_enabled(true)); assert_eq!(gwc_subtitle_code(false), 1); assert_eq!(gwc_switch_icon_code(true), 1);
    }
}
