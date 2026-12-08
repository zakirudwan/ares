//! Desktop OS gate and tray preference plans.
//!
//! MethodChannels, SharedPreferences and Dart originals stay in Dart.

/// Dart `isDesktopOs`: 1 desktop, 0 not desktop, -1 unknown
/// platform index declines to Dart. Index order follows
/// TargetPlatform: 0 android, 1 fuchsia, 2 iOS, 3 linux,
/// 4 macOS, 5 windows. Web is never desktop.
#[flutter_rust_bridge::frb(sync)]
pub fn is_desktop_os_code(is_web: bool, platform_index: i32) -> i32 {
    match platform_index {
        0..=5 => i32::from(!is_web && matches!(platform_index, 3..=5)),
        _ => -1,
    }
}

/// Dart `closeToTray`: only applies while the tray icon is on.
#[flutter_rust_bridge::frb(sync)]
pub fn close_to_tray_code(tray_enabled: bool, close_setting: bool) -> i32 {
    i32::from(tray_enabled && close_setting)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn desktop_gate_matches_dart() {
        assert_eq!(is_desktop_os_code(false, 3), 1);
        assert_eq!(is_desktop_os_code(false, 4), 1);
        assert_eq!(is_desktop_os_code(false, 5), 1);
        assert_eq!(is_desktop_os_code(false, 0), 0);
        assert_eq!(is_desktop_os_code(false, 1), 0);
        assert_eq!(is_desktop_os_code(false, 2), 0);
        assert_eq!(is_desktop_os_code(true, 5), 0);
        assert_eq!(is_desktop_os_code(false, 9), -1);
        assert_eq!(close_to_tray_code(true, true), 1);
        assert_eq!(close_to_tray_code(false, true), 0);
        assert_eq!(close_to_tray_code(true, false), 0);
    }
}
