//! Chat density and text size preference plans.
//!
//! Dart keeps SharedPreferences, EdgeInsets, TextScaler and the
//! original enum logic as fallback. Only storage decoding and
//! geometry numbers move.

/// Dart `ChatDensity.fromStorage`: 1 compact, 0 comfortable
/// (anything else, including null, is comfortable).
#[flutter_rust_bridge::frb(sync)]
pub fn chat_density_code(storage: Option<String>) -> i32 {
    match storage.as_deref() {
        Some("compact") => 1,
        _ => 0,
    }
}

/// Bubble geometry for a density code, in Dart getter order:
/// margin h/v, padding h/v, radius, max width inset, sender
/// label gap, body bottom gap, list end padding, shows sender
/// label as 1 or 0. Unknown codes decline with an empty vec.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_density_geometry(code: i32) -> Vec<f64> {
    match code {
        1 => vec![12.0, 2.0, 12.0, 6.0, 14.0, 48.0, 0.0, 0.0, 0.0, 0.0],
        0 => vec![16.0, 4.0, 16.0, 12.0, 18.0, 80.0, 6.0, 4.0, 4.0, 1.0],
        _ => Vec::new(),
    }
}

/// Dart `TextSizePreference.fromStorage`: 0 system, 1 small,
/// 2 standard (storage default), 3 large, 4 extra large.
/// Anything else, including null, is system.
#[flutter_rust_bridge::frb(sync)]
pub fn text_size_code(storage: Option<String>) -> i32 {
    match storage.as_deref() {
        Some("small") => 1,
        Some("default") => 2,
        Some("large") => 3,
        Some("extra_large") => 4,
        _ => 0,
    }
}

/// Multiplier for a text size code. Unknown codes decline -1.
#[flutter_rust_bridge::frb(sync)]
pub fn text_size_multiplier(code: i32) -> f64 {
    match code {
        0 | 2 => 1.0,
        1 => 0.90,
        3 => 1.15,
        4 => 1.30,
        _ => -1.0,
    }
}

/// Rounded percent label value for a multiplier, matching Dart
/// `(multiplier * 100).round()` (half away from zero).
/// Non-finite input declines -1.
#[flutter_rust_bridge::frb(sync)]
pub fn text_size_percent(multiplier: f64) -> i32 {
    if !multiplier.is_finite() {
        return -1;
    }
    (multiplier * 100.0).round() as i32
}


/// Dart `ThemePreferenceStore.readPalette` index into
/// HermesPalette.values; unknown or null is gold (0).
#[flutter_rust_bridge::frb(sync)]
pub fn theme_palette_code(storage: Option<String>) -> i32 {
    match storage.as_deref() {
        Some("purple") => 1,
        Some("orange") => 2,
        Some("green") => 3,
        Some("blue") => 4,
        Some("red") => 5,
        Some("teal") => 6,
        Some("pink") => 7,
        Some("indigo") => 8,
        Some("cyan") => 9,
        _ => 0,
    }
}

/// Dart `ThemePreferenceStore.readMode`: 1 light, 2 dark,
/// 0 system for anything else including null.
#[flutter_rust_bridge::frb(sync)]
pub fn theme_mode_code(storage: Option<String>) -> i32 {
    match storage.as_deref() {
        Some("light") => 1,
        Some("dark") => 2,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presentation_prefs_match_dart() {
        assert_eq!(chat_density_code(Some("compact".into())), 1);
        assert_eq!(chat_density_code(Some("comfortable".into())), 0);
        assert_eq!(chat_density_code(None), 0);
        assert_eq!(chat_density_code(Some("Compact".into())), 0);
        assert_eq!(chat_density_geometry(1)[4], 14.0);
        assert_eq!(chat_density_geometry(0)[5], 80.0);
        assert!(chat_density_geometry(7).is_empty());
        assert_eq!(text_size_code(Some("extra_large".into())), 4);
        assert_eq!(text_size_code(Some("default".into())), 2);
        assert_eq!(text_size_code(None), 0);
        assert_eq!(text_size_multiplier(1), 0.90);
        assert_eq!(text_size_multiplier(9), -1.0);
        assert_eq!(text_size_percent(1.15), 115);
        assert_eq!(text_size_percent(f64::NAN), -1);
        assert_eq!(theme_palette_code(Some("cyan".into())), 9);
        assert_eq!(theme_palette_code(Some("gold".into())), 0);
        assert_eq!(theme_palette_code(None), 0);
        assert_eq!(theme_mode_code(Some("dark".into())), 2);
        assert_eq!(theme_mode_code(Some("auto".into())), 0);
    }
}
