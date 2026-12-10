//! Pure decisions from `core/widgets/keyboard_shortcuts_settings_card.dart`.
//! Only flags/codes/counts cross; action ids, key names, chords and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn kssc_apple_symbols(is_macos: bool, is_ios: bool) -> bool { is_macos || is_ios }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_is_narrow(width: f64) -> bool { width < 480.0 }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_route_code(is_narrow: bool) -> i64 { if is_narrow { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_should_apply_rebind(next_is_null: bool) -> bool { !next_is_null }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_show_card(desktop_available: bool) -> bool { desktop_available }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_editing_warning_for(is_custom: bool, reverted: bool, text_editing: bool) -> bool { is_custom && !reverted && text_editing }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_reset_all_shown(count: i64) -> bool { count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_conflicts_shown(count: i64) -> bool { count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_editing_shown(count: i64) -> bool { count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_reset_shown(is_custom: bool) -> bool { is_custom }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_initial_key_code(supported: bool) -> i64 { if supported { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_has_modifier(meta: bool, ctrl: bool, alt: bool) -> bool { meta || ctrl || alt }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_key_event_gate(is_key_down: bool, is_modifier_key: bool) -> i64 { if is_key_down && !is_modifier_key { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_loop_modifier(meta: bool, ctrl: bool, alt: bool) -> bool { meta || ctrl || alt }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_editor_warning_code(has_modifier: bool, text_editing: bool) -> i64 { if !has_modifier { 0 } else if text_editing { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_title_code(title_is_null: bool) -> i64 { if title_is_null { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_editor_layout_code(fullscreen: bool) -> i64 { if fullscreen { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_chip_select(selected: bool) -> bool { selected }
#[flutter_rust_bridge::frb(sync)]
pub fn kssc_save_enabled(has_modifier: bool) -> bool { has_modifier }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn kssc_decisions() {
        assert!(kssc_apple_symbols(true,false)); assert!(!kssc_apple_symbols(false,false));
        assert!(kssc_is_narrow(479.0)); assert!(!kssc_is_narrow(480.0));
        assert_eq!(kssc_route_code(true),1); assert_eq!(kssc_route_code(false),0);
        assert!(!kssc_should_apply_rebind(true)); assert!(kssc_show_card(true));
        assert!(kssc_editing_warning_for(true,false,true)); assert!(!kssc_editing_warning_for(true,true,true));
        assert!(kssc_reset_all_shown(1)); assert!(!kssc_conflicts_shown(0)); assert!(kssc_editing_shown(2));
        assert!(kssc_reset_shown(true)); assert_eq!(kssc_initial_key_code(false),0);
        assert!(!kssc_has_modifier(false,false,false)); assert!(kssc_loop_modifier(false,true,false));
        assert_eq!(kssc_key_event_gate(true,true),0); assert_eq!(kssc_key_event_gate(true,false),1); assert_eq!(kssc_key_event_gate(false,false),0);
        assert_eq!(kssc_editor_warning_code(false,true),0); assert_eq!(kssc_editor_warning_code(true,true),1); assert_eq!(kssc_editor_warning_code(true,false),2);
        assert_eq!(kssc_title_code(true),1); assert_eq!(kssc_editor_layout_code(true),1);
        assert!(kssc_chip_select(true)); assert!(!kssc_save_enabled(false));
    }
}
