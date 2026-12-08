//! Global-hotkey validation and tray policy decisions. Dart keeps channels,
//! objects, labels and originals as fallback.

fn apple(platform: i32) -> bool {
    // TargetPlatform: android 0, fuchsia 1, iOS 2, linux 3, macOS 4, windows 5.
    matches!(platform, 2 | 4)
}

/// 1 when the platform is Apple (macOS/iOS).
#[flutter_rust_bridge::frb(sync)]
pub fn hotkey_apple_code(platform: i32) -> i32 {
    i32::from(apple(platform))
}

const RESERVED_APPLE: &[&str] = &[
    "meta+space",
    "ctrl+space",
    "meta+alt+space",
    "meta+keyQ",
    "meta+keyW",
    "meta+keyH",
    "meta+keyM",
    "meta+tab",
    "meta+shift+tab",
    "meta+backquote",
    "meta+shift+digit3",
    "meta+shift+digit4",
    "meta+shift+digit5",
    "meta+ctrl+keyQ",
    "meta+ctrl+space",
];

const RESERVED_OTHER: &[&str] = &[
    "alt+tab",
    "alt+shift+tab",
    "alt+space",
    "alt+escape",
    "ctrl+escape",
    "ctrl+shift+escape",
    "ctrl+alt+delete",
    "ctrl+alt+keyT",
    "ctrl+alt+keyL",
];

fn serialize(meta: bool, ctrl: bool, shift: bool, alt: bool, key: &str) -> String {
    let mut parts: Vec<&str> = Vec::new();
    if meta {
        parts.push("meta");
    }
    if ctrl {
        parts.push("ctrl");
    }
    if shift {
        parts.push("shift");
    }
    if alt {
        parts.push("alt");
    }
    parts.push(key);
    parts.join("+")
}

/// Hotkey verdict [problem, binding index]: problem 0 ok, 1 noModifier,
/// 2 superKey, 3 reserved, 4 inAppShortcut. Ragged binding arrays decline
/// [-1, -1]. On non-Apple, an uncustomized Cmd binding also answers to Ctrl.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn hotkey_check_plan(
    platform: i32,
    meta: bool,
    ctrl: bool,
    alt: bool,
    serialized: String,
    binding_keys: Vec<String>,
    binding_meta: Vec<bool>,
    binding_ctrl: Vec<bool>,
    binding_shift: Vec<bool>,
    binding_alt: Vec<bool>,
) -> Vec<i32> {
    let n = binding_keys.len();
    if binding_meta.len() != n
        || binding_ctrl.len() != n
        || binding_shift.len() != n
        || binding_alt.len() != n
    {
        return vec![-1, -1];
    }
    let is_apple = apple(platform);
    if !is_apple && meta {
        return vec![2, -1];
    }
    if !(meta || ctrl || alt) {
        return vec![1, -1];
    }
    let reserved = if is_apple {
        RESERVED_APPLE
    } else {
        RESERVED_OTHER
    };
    if reserved.contains(&serialized.as_str()) {
        return vec![3, -1];
    }
    for i in 0..n {
        let binding = serialize(
            binding_meta[i],
            binding_ctrl[i],
            binding_shift[i],
            binding_alt[i],
            &binding_keys[i],
        );
        if binding == serialized {
            return vec![4, i as i32];
        }
        if !is_apple && binding_meta[i] && !binding_ctrl[i] {
            let mirror = serialize(
                false,
                true,
                binding_shift[i],
                binding_alt[i],
                &binding_keys[i],
            );
            if mirror == serialized {
                return vec![4, i as i32];
            }
        }
    }
    vec![0, -1]
}

/// Start gate shared by both controllers: not started and not disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn desktop_start_code(started: bool, disposed: bool) -> i32 {
    i32::from(!started && !disposed)
}

/// Apply plan: 0 unregister+off, 1 unregister+invalid, 2 already
/// registered, 3 unregister then register with the runner.
#[flutter_rust_bridge::frb(sync)]
pub fn hotkey_apply_code(
    disposed: bool,
    enabled: bool,
    verdict_ok: bool,
    registered_same: bool,
) -> i32 {
    if disposed || !enabled {
        0
    } else if !verdict_ok {
        1
    } else if registered_same {
        2
    } else {
        3
    }
}

/// Runner register result: 0 registered, 1 conflict, 2 invalid,
/// 3 unsupported (anything else, including null).
#[flutter_rust_bridge::frb(sync)]
pub fn hotkey_result_code(result: String, present: bool) -> i32 {
    if !present {
        return 3;
    }
    match result.as_str() {
        "registered" => 0,
        "conflict" => 1,
        "invalid" => 2,
        _ => 3,
    }
}

/// Incoming call gate: 1 only for onHotKey while live and registered.
#[flutter_rust_bridge::frb(sync)]
pub fn hotkey_call_code(method: String, disposed: bool, registered: bool) -> i32 {
    i32::from(method == "onHotKey" && !disposed && registered)
}

/// Dispose gate: 1 when this dispose should run.
#[flutter_rust_bridge::frb(sync)]
pub fn desktop_dispose_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Tray action index by wire id, -1 unknown or non-string.
#[flutter_rust_bridge::frb(sync)]
pub fn tray_action_index(wire: String, is_string: bool) -> i32 {
    if !is_string {
        return -1;
    }
    match wire.as_str() {
        "open" => 0,
        "new-chat" => 1,
        "quick-entry" => 2,
        "pause-notifications" => 3,
        "quit" => 4,
        _ => -1,
    }
}

/// Menu action indices in order; quick-entry only when available.
#[flutter_rust_bridge::frb(sync)]
pub fn tray_menu_plan(quick_available: bool) -> Vec<i32> {
    if quick_available {
        vec![0, 1, 2, 3, 4]
    } else {
        vec![0, 1, 3, 4]
    }
}

/// Apply plan: 0 skip (off, nothing installed), 1 call runner enabled,
/// 2 call runner disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn tray_apply_code(disposed: bool, enabled_pref: bool, installed: bool) -> i32 {
    let enabled = !disposed && enabled_pref;
    if !enabled && !installed {
        0
    } else if enabled {
        1
    } else {
        2
    }
}

/// Tray status index: 0 off, 1 shown, 2 unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn tray_status_code(enabled: bool, shown: bool) -> i32 {
    if !enabled {
        0
    } else if shown {
        1
    } else {
        2
    }
}

/// Incoming tray call [kind, action]: kind 0 ignore, 1 status update,
/// 2 dispatch action. Quick-entry dispatches only when offered.
#[flutter_rust_bridge::frb(sync)]
pub fn tray_call_plan(
    method: String,
    disposed: bool,
    tray_enabled: bool,
    action_index: i32,
    quick_available: bool,
) -> Vec<i32> {
    if disposed {
        return vec![0, -1];
    }
    if method == "onTrayStatus" {
        return if tray_enabled {
            vec![1, -1]
        } else {
            vec![0, -1]
        };
    }
    if method != "onTrayAction" || action_index < 0 {
        return vec![0, -1];
    }
    if action_index == 2 && !quick_available {
        return vec![0, -1];
    }
    vec![2, action_index]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn check(platform: i32, meta: bool, ctrl: bool, alt: bool, s: &str) -> Vec<i32> {
        hotkey_check_plan(
            platform,
            meta,
            ctrl,
            alt,
            s.to_string(),
            vec!["keyK".into()],
            vec![true],
            vec![false],
            vec![false],
            vec![false],
        )
    }

    #[test]
    fn hotkey_decisions() {
        assert_eq!(hotkey_apple_code(4), 1);
        assert_eq!(hotkey_apple_code(5), 0);
        assert_eq!(check(4, true, false, false, "meta+space"), vec![3, -1]);
        assert_eq!(check(5, true, false, false, "meta+keyK"), vec![2, -1]);
        assert_eq!(check(5, false, false, false, "keyK"), vec![1, -1]);
        assert_eq!(check(4, true, false, false, "meta+keyK"), vec![4, 0]);
        // Ctrl mirror of the Cmd binding collides on Windows.
        assert_eq!(check(5, false, true, false, "ctrl+keyK"), vec![4, 0]);
        assert_eq!(check(5, false, true, false, "ctrl+keyJ"), vec![0, -1]);
        assert_eq!(
            hotkey_check_plan(5, false, true, false, "ctrl+keyJ".into(), vec![], vec![true], vec![], vec![], vec![]),
            vec![-1, -1]
        );
        assert_eq!(hotkey_apply_code(false, true, true, false), 3);
        assert_eq!(hotkey_apply_code(false, true, false, false), 1);
        assert_eq!(hotkey_result_code("conflict".into(), true), 1);
        assert_eq!(hotkey_result_code(String::new(), false), 3);
        assert_eq!(hotkey_call_code("onHotKey".into(), false, true), 1);
    }

    #[test]
    fn tray_decisions() {
        assert_eq!(tray_action_index("quit".into(), true), 4);
        assert_eq!(tray_action_index("quit".into(), false), -1);
        assert_eq!(tray_menu_plan(false), vec![0, 1, 3, 4]);
        assert_eq!(tray_apply_code(false, false, false), 0);
        assert_eq!(tray_apply_code(true, true, true), 2);
        assert_eq!(tray_status_code(true, false), 2);
        assert_eq!(
            tray_call_plan("onTrayAction".into(), false, true, 2, false),
            vec![0, -1]
        );
        assert_eq!(
            tray_call_plan("onTrayStatus".into(), false, true, -1, false),
            vec![1, -1]
        );
    }
}
