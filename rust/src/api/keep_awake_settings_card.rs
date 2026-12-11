//! Keep-awake settings card decisions from
//! `lib/core/widgets/keep_awake_settings_card.dart`.
//!
//! Widget tree, l10n text, prefs storage, the power channel and every
//! side effect stay Dart; Dart encodes enums with explicit switches
//! (never raw `.index`) and keeps the original expression as fallback.
//! Unknown enum codes decline with -1 so Dart falls back.

/// _probeRunner: 1 = setState the probed support flag, 0 = drop.
/// Dart passes `supported != _runnerSupported` computed after the
/// await; mounted is read at that same point, never hoisted.
#[flutter_rust_bridge::frb(sync)]
pub fn kac_probe_apply_code(mounted: bool, changed: bool) -> i64 {
    if mounted && changed {
        1
    } else {
        0
    }
}

/// _screenOnly: platform 0=android, 1=fuchsia, 2=iOS, 3=linux,
/// 4=macOS, 5=windows; 1 only for android/iOS (screen stays on),
/// 0 for desktops (system stays awake).
#[flutter_rust_bridge::frb(sync)]
pub fn kac_screen_only_code(platform_code: i64) -> i64 {
    match platform_code {
        0 | 2 => 1,
        1 | 3 | 4 | 5 => 0,
        _ => -1,
    }
}

/// _modeLabel code: mode 0=off, 1=whileWorking, 2=always.
#[flutter_rust_bridge::frb(sync)]
pub fn kac_mode_label_code(mode_code: i64) -> i64 {
    match mode_code {
        0..=2 => mode_code,
        _ => -1,
    }
}

/// _modeDescription code: screen-only picks the mobile help strings
/// 0..=2, desktop picks 3..=5, both in off/whileWorking/always order.
#[flutter_rust_bridge::frb(sync)]
pub fn kac_mode_description_code(screen_only: bool, mode_code: i64) -> i64 {
    match mode_code {
        0..=2 => {
            if screen_only {
                mode_code
            } else {
                mode_code + 3
            }
        }
        _ => -1,
    }
}

/// build gate: 0 = SizedBox.shrink (runner unsupported, header hidden
/// with it), 1 = render the card.
#[flutter_rust_bridge::frb(sync)]
pub fn kac_card_visible_code(runner_supported: bool) -> i64 {
    if runner_supported {
        1
    } else {
        0
    }
}

/// Card title: 1 = mobile title, 0 = desktop title.
#[flutter_rust_bridge::frb(sync)]
pub fn kac_title_code(screen_only: bool) -> i64 {
    if screen_only {
        1
    } else {
        0
    }
}

/// ChoiceChip selected: 1 only when the chip mode is the stored mode.
/// Both are enum codes encoded by Dart switches, never raw text.
#[flutter_rust_bridge::frb(sync)]
pub fn kac_chip_selected_code(selected_code: i64, mode_code: i64) -> i64 {
    match (selected_code, mode_code) {
        (0..=2, 0..=2) => {
            if selected_code == mode_code {
                1
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Header wrap: 0 = card alone, 1 = Column(header, card).
#[flutter_rust_bridge::frb(sync)]
pub fn kac_header_code(has_header: bool) -> i64 {
    if has_header {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kac_codes() {
        assert_eq!(kac_probe_apply_code(true, true), 1);
        assert_eq!(kac_probe_apply_code(true, false), 0);
        assert_eq!(kac_probe_apply_code(false, true), 0);
        assert_eq!(kac_probe_apply_code(false, false), 0);

        for p in 0..=5 {
            assert_eq!(kac_screen_only_code(p), if p == 0 || p == 2 { 1 } else { 0 });
        }
        assert_eq!(kac_screen_only_code(6), -1);
        assert_eq!(kac_screen_only_code(-1), -1);

        for m in 0..=2 {
            assert_eq!(kac_mode_label_code(m), m);
            assert_eq!(kac_mode_description_code(true, m), m);
            assert_eq!(kac_mode_description_code(false, m), m + 3);
        }
        assert_eq!(kac_mode_label_code(3), -1);
        assert_eq!(kac_mode_description_code(true, 3), -1);
        assert_eq!(kac_mode_description_code(false, -1), -1);

        assert_eq!(kac_card_visible_code(true), 1);
        assert_eq!(kac_card_visible_code(false), 0);
        assert_eq!(kac_title_code(true), 1);
        assert_eq!(kac_title_code(false), 0);

        for s in 0..=2 {
            for m in 0..=2 {
                assert_eq!(kac_chip_selected_code(s, m), if s == m { 1 } else { 0 });
            }
        }
        assert_eq!(kac_chip_selected_code(3, 0), -1);
        assert_eq!(kac_chip_selected_code(0, 3), -1);

        assert_eq!(kac_header_code(true), 1);
        assert_eq!(kac_header_code(false), 0);
    }
}
