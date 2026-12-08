//! Canonical-rewind and profile-presentation decisions. Dart keeps
//! maps, objects, colours and originals as fallback.

const LIMIT: f64 = 9_007_199_254_740_992.0;
const TRUNCATE: [&str; 7] = [
    "confirm_truncate",
    "confirm_empty_truncate",
    "confirm_deep_truncate",
    "truncate_before_row_id",
    "truncate_before_message_id",
    "truncate_before_user_ordinal",
    "rebind_survivor_row_ids",
];
const TARGET: [&str; 3] = [
    "truncate_before_row_id",
    "truncate_before_message_id",
    "truncate_before_user_ordinal",
];

/// Split verdict: 0 no truncation key (null), 1 rewind to row,
/// 2 target named without durable row (throw), 3 plain submit,
/// -1 decline inexact row so Dart int stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn rewind_split_code(keys: Vec<String>, row_is_int: bool, row: f64) -> i32 {
    if !keys.iter().any(|k| TRUNCATE.contains(&k.as_str())) {
        return 0;
    }
    if row_is_int && (!row.is_finite() || row.abs() > LIMIT) {
        return -1;
    }
    if row_is_int && row > 0.0 {
        return 1;
    }
    if keys.iter().any(|k| TARGET.contains(&k.as_str())) {
        2
    } else {
        3
    }
}

/// Revision note verdict: 1 store revision, 0 ignore, -1 decline
/// inexact values. Mode: 0 session.info, 1 session.updated,
/// 2 session.mutate result, 3 other result, 4 fence refusal.
/// Raise-only modes (1, 2, 4) never move backwards; `matches`
/// carries Dart's payload-session check for mode 1.
#[flutter_rust_bridge::frb(sync)]
pub fn rewind_revision_code(
    mode: i32,
    matches: bool,
    has_known: bool,
    known: f64,
    revision: f64,
) -> i32 {
    if !revision.is_finite()
        || revision.abs() > LIMIT
        || (has_known && (!known.is_finite() || known.abs() > LIMIT))
    {
        return -1;
    }
    match mode {
        0 | 3 => 1,
        1 if !matches => 0,
        1 | 2 | 4 => i32::from(!has_known || revision > known),
        _ => 0,
    }
}

/// 1 when an error reason is a fence refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn fence_refusal_code(reason: String) -> i32 {
    i32::from(reason == "revision_conflict" || reason == "stale_generation")
}

/// Profile colour: [1, rgb] for `#rrggbb`, else [0].
#[flutter_rust_bridge::frb(sync)]
pub fn profile_color_plan(value: String) -> Vec<i32> {
    let b = value.as_bytes();
    if b.len() == 7 && b[0] == b'#' && b[1..].iter().all(u8::is_ascii_hexdigit) {
        let rgb = i32::from_str_radix(&value[1..], 16).unwrap_or(0);
        vec![1, rgb]
    } else {
        vec![0]
    }
}

/// 1 when a skin id matches `^[a-zA-Z0-9_-]{1,64}$`.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_skin_code(id: String) -> i32 {
    i32::from(
        (1..=64).contains(&id.len())
            && id
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-'),
    )
}

const PRESETS: [(&str, &str); 12] = [
    ("nous", "ffffff 1f2328 0053fd 0d1117 e6edf3 4a84fe"),
    ("github", "ffffff 1f2328 196d31 0d1117 e6edf3 4f9e5e"),
    ("catppuccin", "eff1f5 4c4f69 6d2ebf 1e1e2e cdd6f4 cba6f7"),
    ("everforest", "fdf6e3 5c6a72 586b35 2d353b d3c6aa a7c080"),
    ("solarized", "fdf6e3 1f1f1f 675e34 002b36 839496 6ea1c4"),
    ("nous-alt", "f8faff 17171a 0053fd 0d2f86 ffe6cb ffe6cb"),
    ("classic", "f5f5f5 2b2109 d89b04 1a1a2e fff8dc ffbf00"),
    ("midnight", "08081c ddd6ff ddd6ff"),
    ("ember", "160800 ffd8b0 ffd8b0"),
    ("mono", "0e0e0e eaeaea eaeaea"),
    ("cyberpunk", "000a00 00ff41 00ff41"),
    ("slate", "0d1117 c9d1d9 c9d1d9"),
];

/// Preset colour hexes for a skin, empty when not a preset.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_preset_colors(id: String) -> Vec<String> {
    PRESETS
        .iter()
        .find(|(name, _)| *name == id)
        .map(|(_, colors)| colors.split(' ').map(str::to_string).collect())
        .unwrap_or_default()
}

/// ThemeMode index (system, light, dark) by name, or -1.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_mode_index(name: String) -> i32 {
    match name.as_str() {
        "system" => 0,
        "light" => 1,
        "dark" => 2,
        _ => -1,
    }
}

/// Outer-split percent bucket 40/50/60 from weights; -1 decline
/// empty/non-finite/non-positive weights.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_geometry_percent(weights: Vec<f64>) -> i32 {
    if weights.is_empty()
        || weights
            .iter()
            .any(|w| !w.is_finite() || *w <= 0.0 || *w > 1e9)
    {
        return -1;
    }
    let total: f64 = weights.iter().sum();
    let pct = weights[0] / total * 100.0;
    if pct < 45.0 {
        40
    } else if pct > 55.0 {
        60
    } else {
        50
    }
}

/// 1 when ink on a background luminance is black, else 0 (white);
/// -1 decline non-finite.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_ink_code(luminance: f64) -> i32 {
    if !luminance.is_finite() {
        -1
    } else {
        i32::from(luminance > 0.179)
    }
}

/// 1 when foreground contrast is legible either way round
/// (>= 4.5 or <= 1/4.5); -1 decline non-finite.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_contrast_code(background: f64, foreground: f64) -> i32 {
    if !background.is_finite() || !foreground.is_finite() {
        return -1;
    }
    let contrast = (background + 0.05) / (foreground + 0.05);
    i32::from(contrast >= 4.5 || contrast <= 1.0 / 4.5)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rewind_decisions() {
        let k = |v: &[&str]| v.iter().map(|s| s.to_string()).collect::<Vec<_>>();
        assert_eq!(rewind_split_code(k(&["session_id"]), false, 0.0), 0);
        assert_eq!(
            rewind_split_code(k(&["truncate_before_row_id"]), true, 7.0),
            1
        );
        assert_eq!(
            rewind_split_code(k(&["truncate_before_message_id"]), false, 0.0),
            2
        );
        assert_eq!(
            rewind_split_code(k(&["confirm_truncate"]), false, 0.0),
            3
        );
        assert_eq!(
            rewind_split_code(k(&["truncate_before_row_id"]), true, 1e20),
            -1
        );
        assert_eq!(rewind_revision_code(0, true, true, 9.0, 3.0), 1);
        assert_eq!(rewind_revision_code(1, false, false, 0.0, 3.0), 0);
        assert_eq!(rewind_revision_code(2, true, true, 9.0, 3.0), 0);
        assert_eq!(rewind_revision_code(4, true, true, 9.0, 10.0), 1);
        assert_eq!(fence_refusal_code("stale_generation".into()), 1);
        assert_eq!(fence_refusal_code("other".into()), 0);
    }

    #[test]
    fn profile_decisions() {
        assert_eq!(profile_color_plan("#0053fd".into()), vec![1, 0x0053fd]);
        assert_eq!(profile_color_plan("red".into()), vec![0]);
        assert_eq!(profile_skin_code("nous-alt".into()), 1);
        assert_eq!(profile_skin_code("bad id".into()), 0);
        assert_eq!(profile_preset_colors("mono".into()).len(), 3);
        assert!(profile_preset_colors("custom".into()).is_empty());
        assert_eq!(profile_mode_index("dark".into()), 2);
        assert_eq!(profile_geometry_percent(vec![1.0, 3.0]), 40);
        assert_eq!(profile_geometry_percent(vec![1.0, 1.0]), 50);
        assert_eq!(profile_geometry_percent(vec![3.0, 1.0]), 60);
        assert_eq!(profile_geometry_percent(vec![]), -1);
        assert_eq!(profile_ink_code(0.5), 1);
        assert_eq!(profile_ink_code(0.01), 0);
        assert_eq!(profile_contrast_code(1.0, 0.0), 1);
        assert_eq!(profile_contrast_code(0.2, 0.21), 0);
    }
}
