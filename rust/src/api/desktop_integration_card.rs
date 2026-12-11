//! Desktop integration card decisions from
//! `lib/core/desktop/desktop_integration_card.dart`.
//!
//! Widget tree, l10n text, chord parsing/formatting, prefs storage and
//! every side effect stay Dart; Dart encodes enums with explicit
//! switches (never raw `.index`) and keeps the original expression as
//! fallback. Unknown enum codes decline with -1 so Dart falls back.

/// hotkeyProblemText code: problem 0=null, 1=noModifier, 2=superKey,
/// 3=reserved, 4=inAppShortcut. Null and noModifier share text 0,
/// matching the Dart `noModifier || null` switch arm.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_problem_text_code(problem_code: i64) -> i64 {
    match problem_code {
        0 | 1 => 0,
        2 => 1,
        3 => 2,
        4 => 3,
        _ => -1,
    }
}

/// _changeHotkey first gate: 1 only when a chord was chosen and the
/// context is still mounted. The check itself is computed in Dart
/// only after this gate passes (two-stage, never eager).
#[flutter_rust_bridge::frb(sync)]
pub fn dic_change_proceed_code(has_next: bool, context_mounted: bool) -> i64 {
    if has_next && context_mounted {
        1
    } else {
        0
    }
}

/// _changeHotkey second gate: 1 = save the chord, 0 = rejection
/// snackbar and return.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_change_apply_code(check_ok: bool) -> i64 {
    if check_ok {
        1
    } else {
        0
    }
}

/// Chord source: 1 = parsed stored chord, 0 = platform default. Dart
/// parses first and only calls the default in the 0 branch (`??`
/// stays lazy).
#[flutter_rust_bridge::frb(sync)]
pub fn dic_chord_source_code(has_parsed: bool) -> i64 {
    if has_parsed {
        1
    } else {
        0
    }
}

/// Apple symbols in the chord label: platform 0=android, 1=fuchsia,
/// 2=iOS, 3=linux, 4=macOS, 5=windows; 1 only for macOS.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_apple_symbols_code(platform_code: i64) -> i64 {
    match platform_code {
        4 => 1,
        0..=5 => 0,
        _ => -1,
    }
}

/// hotkeyText code: status 0=off, 1=registered, 2=conflict,
/// 3=unsupported, 4=invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_hotkey_text_code(status_code: i64) -> i64 {
    match status_code {
        0..=4 => status_code,
        _ => -1,
    }
}

/// _supportGate outer: 0 = shrink immediately (no listenable),
/// 1 = install the ValueListenableBuilder.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_support_present_code(has_support: bool) -> i64 {
    if has_support {
        1
    } else {
        0
    }
}

/// _supportGate inner: value -1=null (not answered yet, shrink inside
/// the builder), 1=true supported, 0=false unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_support_value_code(value_code: i64) -> i64 {
    match value_code {
        -1 => 0,
        1 => 1,
        0 => 2,
        _ => -1,
    }
}

/// Close-to-tray switch enabled only while the tray switch is on;
/// 0 = onChanged null (disabled).
#[flutter_rust_bridge::frb(sync)]
pub fn dic_close_to_tray_enabled_code(tray_enabled: bool) -> i64 {
    if tray_enabled {
        1
    } else {
        0
    }
}

/// Tray status note: status 0=off, 1=shown, 2=unsupported; 1 only
/// for unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_tray_status_note_code(status_code: i64) -> i64 {
    match status_code {
        2 => 1,
        0..=2 => 0,
        _ => -1,
    }
}

/// Reset-to-default button visible only when a custom chord is stored.
#[flutter_rust_bridge::frb(sync)]
pub fn dic_reset_visible_code(has_hotkey_chord: bool) -> i64 {
    if has_hotkey_chord {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dic_codes() {
        // null and noModifier share text 0
        assert_eq!(dic_problem_text_code(0), 0);
        assert_eq!(dic_problem_text_code(1), 0);
        assert_eq!(dic_problem_text_code(2), 1);
        assert_eq!(dic_problem_text_code(3), 2);
        assert_eq!(dic_problem_text_code(4), 3);
        assert_eq!(dic_problem_text_code(5), -1);
        assert_eq!(dic_problem_text_code(-1), -1);

        assert_eq!(dic_change_proceed_code(true, true), 1);
        assert_eq!(dic_change_proceed_code(false, true), 0);
        assert_eq!(dic_change_proceed_code(true, false), 0);
        assert_eq!(dic_change_proceed_code(false, false), 0);

        assert_eq!(dic_change_apply_code(true), 1);
        assert_eq!(dic_change_apply_code(false), 0);

        assert_eq!(dic_chord_source_code(true), 1);
        assert_eq!(dic_chord_source_code(false), 0);

        for p in 0..=5 {
            assert_eq!(dic_apple_symbols_code(p), if p == 4 { 1 } else { 0 });
        }
        assert_eq!(dic_apple_symbols_code(6), -1);
        assert_eq!(dic_apple_symbols_code(-1), -1);

        for s in 0..=4 {
            assert_eq!(dic_hotkey_text_code(s), s);
        }
        assert_eq!(dic_hotkey_text_code(5), -1);
        assert_eq!(dic_hotkey_text_code(-1), -1);

        assert_eq!(dic_support_present_code(true), 1);
        assert_eq!(dic_support_present_code(false), 0);

        assert_eq!(dic_support_value_code(-1), 0);
        assert_eq!(dic_support_value_code(1), 1);
        assert_eq!(dic_support_value_code(0), 2);
        assert_eq!(dic_support_value_code(2), -1);
        assert_eq!(dic_support_value_code(-2), -1);

        assert_eq!(dic_close_to_tray_enabled_code(true), 1);
        assert_eq!(dic_close_to_tray_enabled_code(false), 0);

        assert_eq!(dic_tray_status_note_code(0), 0);
        assert_eq!(dic_tray_status_note_code(1), 0);
        assert_eq!(dic_tray_status_note_code(2), 1);
        assert_eq!(dic_tray_status_note_code(3), -1);
        assert_eq!(dic_tray_status_note_code(-1), -1);

        assert_eq!(dic_reset_visible_code(true), 1);
        assert_eq!(dic_reset_visible_code(false), 0);
    }
}
