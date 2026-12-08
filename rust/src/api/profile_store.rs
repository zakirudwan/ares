//! Profile presentation store + presentation scope decisions. Dart
//! keeps SharedPreferences, JSON, UUID validation, digest, objects,
//! widgets and originals as fallback.

/// 1 proceed reading, 0 null, -1 decline inexact length. Exact Dart
/// `read` gate: raw must be a String of at most 64 KiB (UTF-16 units,
/// passed as f64 length from Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_read_gate_code(is_string: bool, length: f64) -> i32 {
    if length.fract() != 0.0 || !(0.0..=9007199254740992.0).contains(&length) {
        return -1;
    }
    i32::from(is_string && length <= 65536.0)
}

/// Layout key suffix: `.generation` only when an installed style with
/// geometry exists, else empty. Exact Dart `workspaceLayoutKey`.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_layout_suffix(has_geometry: bool, generation: String) -> String {
    if has_geometry {
        format!(".{generation}")
    } else {
        String::new()
    }
}

/// 1 explicit profile present, 0 throw. Exact Dart `apply` gate:
/// `gatewayProfile?.isNotEmpty == true` (no trim).
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_apply_gate_code(has_profile: bool, profile_length: f64) -> i32 {
    if profile_length.fract() != 0.0 || profile_length < 0.0 {
        return -1;
    }
    i32::from(has_profile && profile_length > 0.0)
}

/// 1 saved, 0 throw StateError. Exact Dart save verify:
/// setString must return true and the stored value must match.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_save_code(set_ok: bool, stored_matches: bool) -> i32 {
    i32::from(set_ok && stored_matches)
}

/// Rollback after a failed save: 0 leave as-is, 1 restore previous
/// string, 2 remove key. Exact Dart catch block.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_rollback_code(current_matches_raw: bool, previous_is_string: bool) -> i32 {
    if !current_matches_raw {
        0
    } else if previous_is_string {
        1
    } else {
        2
    }
}

/// Snapshot skin: imported skin wins, else `ares-<accent|palette>`.
/// Exact Dart `snapshot` skin choice.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_snapshot_skin(
    next_gen: bool,
    has_imported_skin: bool,
    imported_skin: String,
    accent_name: String,
    palette_name: String,
) -> String {
    if has_imported_skin {
        imported_skin
    } else if next_gen {
        format!("ares-{accent_name}")
    } else {
        format!("ares-{palette_name}")
    }
}

/// Geometry source: 0 saved layout raw, 1 imported geometry,
/// 2 default empty layout. Exact Dart `snapshot` geometry choice.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_geometry_source_code(raw_is_string: bool, has_imported_geometry: bool) -> i32 {
    if raw_is_string {
        0
    } else if has_imported_geometry {
        1
    } else {
        2
    }
}

/// 1 keep parent theme, 0 apply profile theme. Exact Dart
/// ProfileTheme gate: both skin and mode null (style null counts).
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_theme_gate_code(has_skin: bool, has_mode: bool) -> i32 {
    i32::from(!has_skin && !has_mode)
}

/// 1 dark, 0 light, -1 decline unknown mode index. Mode index is
/// Dart ThemeMode.index (system 0, light 1, dark 2), -1 for null.
/// Exact Dart brightness switch.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_brightness_code(mode_index: i32, platform_dark: bool, parent_dark: bool) -> i32 {
    match mode_index {
        0 => i32::from(platform_dark),
        1 => 0,
        2 => 1,
        -1 => i32::from(parent_dark),
        _ => -1,
    }
}

/// 1 notify dependents, 0 not. Exact Dart PresentationScope
/// `updateShouldNotify`: host identity changed.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_notify_code(same_host: bool) -> i32 {
    i32::from(!same_host)
}

/// 1 paint imported theme, 0 plain child. Exact Dart
/// PresentationRoot selected gate.
#[flutter_rust_bridge::frb(sync)]
pub fn pstore_selected_gate_code(has_selected: bool) -> i32 {
    i32::from(has_selected)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_store_gates() {
        assert_eq!(pstore_read_gate_code(true, 65536.0), 1);
        assert_eq!(pstore_read_gate_code(true, 65537.0), 0);
        assert_eq!(pstore_read_gate_code(false, 0.0), 0);
        assert_eq!(pstore_read_gate_code(true, 1.5), -1);
        assert_eq!(pstore_layout_suffix(true, "g1".into()), ".g1");
        assert_eq!(pstore_layout_suffix(false, "g1".into()), "");
        assert_eq!(pstore_apply_gate_code(true, 3.0), 1);
        assert_eq!(pstore_apply_gate_code(true, 0.0), 0);
        assert_eq!(pstore_apply_gate_code(false, 3.0), 0);
        assert_eq!(pstore_save_code(true, true), 1);
        assert_eq!(pstore_save_code(true, false), 0);
        assert_eq!(pstore_save_code(false, true), 0);
        assert_eq!(pstore_rollback_code(false, true), 0);
        assert_eq!(pstore_rollback_code(true, true), 1);
        assert_eq!(pstore_rollback_code(true, false), 2);
    }

    #[test]
    fn profile_store_snapshot_theme() {
        assert_eq!(
            pstore_snapshot_skin(true, true, "imp".into(), "a".into(), "p".into()),
            "imp"
        );
        assert_eq!(
            pstore_snapshot_skin(true, false, "".into(), "a".into(), "p".into()),
            "ares-a"
        );
        assert_eq!(
            pstore_snapshot_skin(false, false, "".into(), "a".into(), "p".into()),
            "ares-p"
        );
        assert_eq!(pstore_geometry_source_code(true, true), 0);
        assert_eq!(pstore_geometry_source_code(false, true), 1);
        assert_eq!(pstore_geometry_source_code(false, false), 2);
        assert_eq!(pstore_theme_gate_code(false, false), 1);
        assert_eq!(pstore_theme_gate_code(true, false), 0);
        assert_eq!(pstore_theme_gate_code(false, true), 0);
        assert_eq!(pstore_brightness_code(0, true, false), 1);
        assert_eq!(pstore_brightness_code(0, false, true), 0);
        assert_eq!(pstore_brightness_code(1, true, true), 0);
        assert_eq!(pstore_brightness_code(2, false, false), 1);
        assert_eq!(pstore_brightness_code(-1, false, true), 1);
        assert_eq!(pstore_brightness_code(7, false, false), -1);
        assert_eq!(pstore_notify_code(true), 0);
        assert_eq!(pstore_notify_code(false), 1);
        assert_eq!(pstore_selected_gate_code(true), 1);
        assert_eq!(pstore_selected_gate_code(false), 0);
    }
}
