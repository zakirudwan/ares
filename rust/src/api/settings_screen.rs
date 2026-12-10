//! Pure visibility/state decisions from `settings_screen.dart`.
//! Only flags and counts cross; ids, labels, locales, voice names and
//! backup secrets stay in Dart.

/// Voice section visible when not parked automotive.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_voice_visible(parked: bool) -> bool { !parked }
/// Notifications section visible.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_notif_visible(parked: bool, local_notif: bool, windows: bool, ng_notif: bool) -> bool {
    !parked && (local_notif || windows) && !ng_notif
}
/// Embedded push item visible.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_push_visible(android_bg: bool, embedded: bool, parked: bool, ng_notif: bool) -> bool {
    android_bg && embedded && !parked && !ng_notif
}
/// Background work section visible.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_background_visible(android_bg: bool) -> bool { android_bg }
/// Desktop integration visible.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_desktop_visible(desktop_os: bool) -> bool { desktop_os }
/// Keyboard shortcuts visible.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_shortcuts_visible(shortcuts: bool) -> bool { shortcuts }
/// Connection item shown when not provided as extra.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_connection_visible(ng_connection_extra: bool) -> bool { !ng_connection_extra }
/// Model picker item shown when not provided as extra.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_models_visible(ng_models_extra: bool) -> bool { !ng_models_extra }
/// Extra item placement code: 0 top list, 1 bottom list.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_extra_item_code(is_sign_out: bool) -> i64 { if is_sign_out { 1 } else { 0 } }
/// Keep-awake title code: 0 mobile, 1 desktop.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_keep_awake_title_code(is_desktop: bool) -> i64 { if is_desktop { 1 } else { 0 } }
/// Voice list state code: 0 loading, 1 empty, 2 list.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_voice_state_code(loading: bool, count: i64) -> i64 {
    if loading { 0 } else if count == 0 { 1 } else { 2 }
}
/// Fall back to language list when no voices.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_voice_fallback_languages(count: i64) -> bool { count == 0 }
/// Accept a language entry.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_language_accept(nonempty: bool, seen: bool) -> bool { nonempty && !seen }
/// Voice label code; male is checked before female, matching Dart order.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_voice_label_code(name_eq_locale: bool, contains_male: bool, contains_female: bool) -> i64 {
    if name_eq_locale { 0 } else if contains_male { 1 } else if contains_female { 2 } else { 3 }
}
/// Notification kind mask: bit0 value, bit1 switch enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_notif_kind_mask(master: bool, kind_on: bool) -> i64 {
    (if master && kind_on { 1 } else { 0 }) | (if master { 2 } else { 0 })
}
/// Version display code: 0 placeholder, 1 version.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_version_code(nonempty: bool) -> i64 { if nonempty { 1 } else { 0 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(ss_voice_visible(false));
        assert!(ss_notif_visible(false, false, true, false));
        assert!(!ss_notif_visible(false, true, false, true));
        assert!(ss_push_visible(true, true, false, false));
        assert!(!ss_push_visible(true, true, true, false));
        assert_eq!(ss_extra_item_code(true), 1);
        assert_eq!(ss_voice_state_code(true, 3), 0);
        assert_eq!(ss_voice_state_code(false, 0), 1);
        assert_eq!(ss_voice_state_code(false, 2), 2);
        // Dart checks male before female; "female" contains "male".
        assert_eq!(ss_voice_label_code(false, true, true), 1);
        assert_eq!(ss_voice_label_code(false, false, true), 2);
        assert_eq!(ss_notif_kind_mask(true, false), 2);
        assert_eq!(ss_notif_kind_mask(false, true), 0);
        assert_eq!(ss_version_code(false), 0);
    }
}
