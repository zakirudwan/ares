//! Pure decisions from `model_wheel_sheet.dart`. Only flags, codes and
//! counts cross the bridge; ids, names, content and secrets stay in Dart.

/// Item count for the current wheel mode.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_count(models_mode: bool, provider_count: i64, model_count_guarded: i64) -> i64 {
    if models_mode {
        model_count_guarded
    } else {
        provider_count
    }
}

/// Focused index: rounded position wrapped into the item count.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_focus_index(count: i64, position: f64) -> i64 {
    if count == 0 {
        0
    } else {
        (position.round() as i64).rem_euclid(count)
    }
}

/// Shortest wrapped delta from the position to an index.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_wrapped_delta(index: i64, position: f64, count: i64) -> f64 {
    let mut delta = index as f64 - position;
    let half = count as f64 / 2.0;
    while delta > half {
        delta -= count as f64;
    }
    while delta < -half {
        delta += count as f64;
    }
    delta
}

/// Tap refused while switching or with no items.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tap_refused(switching: bool, count: i64) -> bool {
    switching || count == 0
}

/// Starting position for the current model, zero when absent.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_current_position(current_index: i64) -> f64 {
    if current_index < 0 {
        0.0
    } else {
        current_index as f64
    }
}

/// Back action: providers 0, pop 1.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_back_code(models_mode: bool) -> i64 {
    i64::from(!models_mode)
}

/// Tick refused when unmounted, dragging, or empty.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tick_refused(mounted: bool, dragging: bool, count: i64) -> bool {
    !mounted || dragging || count == 0
}

/// Tick delta seconds, capped at 0.04.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tick_dt(diff_micros: i64) -> f64 {
    (diff_micros as f64 / 1e6).min(0.04)
}

/// Target approach factor for a tick.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_target_factor(dt: f64) -> f64 {
    (dt * 15.0).min(1.0)
}

/// Target settled within the epsilon.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_target_settled(diff_abs: f64) -> bool {
    diff_abs < 0.001
}

/// Velocity decay factor for a tick.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_velocity_decay(dt: f64) -> f64 {
    0.035_f64.powf(dt)
}

/// Velocity slow enough to snap to the nearest item.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_velocity_snap(velocity_abs: f64) -> bool {
    velocity_abs < 0.7
}

/// Stage tap refused when empty or unmeasured.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tap_at_refused(count: i64, stage_empty: bool) -> bool {
    count == 0 || stage_empty
}

/// Tap radius outside the ring band.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tap_radius_refused(radius: f64, inner: f64, outer: f64) -> bool {
    radius < inner || radius > outer + 8.0
}

/// Tap offset beyond the visible arc.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tap_offset_refused(offset_abs: f64) -> bool {
    offset_abs > 2.7
}

/// Tap landing too far from an item centre.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tap_exact_refused(exact: f64) -> bool {
    (exact - exact.round()).abs() > 0.58
}

/// Tapped index wrapped into the item count.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_tap_index(exact: f64, count: i64) -> i64 {
    (exact.round() as i64).rem_euclid(count)
}

/// Short label: keep 0, split 1, keep long 2.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_short_split_code(value_len: i64, split_index: i64) -> i64 {
    if value_len <= 15 {
        0
    } else if split_index > 0 {
        1
    } else {
        2
    }
}

/// Item inside the visible arc for the mode.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_item_visible(models_mode: bool, relative_abs: f64) -> bool {
    relative_abs <= if models_mode { 1.35 } else { 2.65 }
}

/// Item mask: bit0 provider, bit1 committed, bit2 selected.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_item_mask(
    models_mode: bool,
    active: bool,
    slug_eq_guarded: bool,
    model_eq_guarded: bool,
) -> i64 {
    let committed = models_mode && slug_eq_guarded && model_eq_guarded;
    i64::from(!models_mode) | (i64::from(committed) << 1) | (i64::from(active || committed) << 2)
}

/// Item opacity: providers fade with distance, models stay solid.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_item_opacity(models_mode: bool, relative_abs: f64) -> f64 {
    if models_mode {
        1.0
    } else {
        (1.0 - relative_abs * 0.22).max(0.3)
    }
}

/// Content: loading 0, error 1, empty hidden 2, empty 3, ready 4.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_content_code(
    loading: bool,
    error_present: bool,
    providers_empty: bool,
    hidden_by_user: bool,
) -> i64 {
    if loading {
        0
    } else if error_present {
        1
    } else if providers_empty && hidden_by_user {
        2
    } else if providers_empty {
        3
    } else {
        4
    }
}

/// Sheet max height for local or remote connections.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_max_height(is_local: bool, media_height: f64) -> f64 {
    (if is_local { 560.0_f64 } else { 500.0 }).min(media_height * 0.85)
}

/// Effort ratio, defaulting to index 4 when unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_effort_ratio(index: i64, count: i64) -> f64 {
    let index = if index < 0 { 4 } else { index };
    index as f64 / (count - 1) as f64
}

/// Nearest effort level index, clamped to the ends.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_level_index(ratio: f64, count: i64) -> i64 {
    ((ratio * (count - 1) as f64).round() as i64).clamp(0, count - 1)
}

/// Slider mask: bit0 has increased, bit1 has decreased, bit2 can
/// increase, bit3 can decrease.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_slider_mask(index: i64, last: i64) -> i64 {
    i64::from(index < last)
        | (i64::from(index > 0) << 1)
        | (i64::from(index < last) << 2)
        | (i64::from(index > 0) << 3)
}

/// Deterministic per-star pseudo-random in [0,1).
#[flutter_rust_bridge::frb(sync)]
pub fn mw_hash(index: i64, salt: i64) -> f64 {
    let mut x = (index * 374_761_393 + salt * 668_265_263) & 0x7fff_ffff;
    x = ((x ^ (x >> 13)) * 1_274_126_177) & 0x7fff_ffff;
    (x & 0xff_ffff) as f64 / 0x100_0000 as f64
}

/// Scroll delta: horizontal wins when larger, sign flipped.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_scroll_delta(dx: f64, dy: f64) -> f64 {
    if dx.abs() > dy.abs() {
        -dx
    } else {
        dy
    }
}

/// Painter fill: committed 0, active 1, idle 2.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_painter_fill_code(committed_eq: bool, active: bool) -> i64 {
    if committed_eq {
        0
    } else if active {
        1
    } else {
        2
    }
}

/// Painter opacity fading with distance, floored at 0.25.
#[flutter_rust_bridge::frb(sync)]
pub fn mw_painter_opacity(relative_abs: f64) -> f64 {
    (1.0 - relative_abs * 0.25).max(0.25)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wheel_geometry() {
        assert_eq!(mw_count(false, 5, 9), 5);
        assert_eq!(mw_count(true, 5, 9), 9);
        assert_eq!(mw_focus_index(0, 3.0), 0);
        assert_eq!(mw_focus_index(5, 6.0), 1);
        assert_eq!(mw_focus_index(5, -1.0), 4);
        assert_eq!(mw_wrapped_delta(0, 4.0, 5), 1.0);
        assert_eq!(mw_wrapped_delta(4, 0.0, 5), -1.0);
        assert!(mw_tap_refused(true, 3));
        assert!(mw_tap_refused(false, 0));
        assert!(!mw_tap_refused(false, 3));
        assert_eq!(mw_current_position(-1), 0.0);
        assert_eq!(mw_current_position(3), 3.0);
        assert_eq!(mw_back_code(true), 0);
        assert_eq!(mw_back_code(false), 1);
        assert!(mw_tick_refused(false, false, 3));
        assert!(mw_tick_refused(true, true, 3));
        assert!(!mw_tick_refused(true, false, 3));
        assert_eq!(mw_tick_dt(16_000), 0.016);
        assert_eq!(mw_tick_dt(1_000_000), 0.04);
        assert_eq!(mw_target_factor(0.01), 0.15);
        assert_eq!(mw_target_factor(1.0), 1.0);
        assert!(mw_target_settled(0.0009));
        assert!(!mw_target_settled(0.001));
        assert!((mw_velocity_decay(1.0) - 0.035).abs() < 1e-12);
        assert!(mw_velocity_snap(0.69));
        assert!(!mw_velocity_snap(0.7));
    }

    #[test]
    fn taps_items_and_slider() {
        assert!(mw_tap_at_refused(0, false));
        assert!(mw_tap_at_refused(3, true));
        assert!(!mw_tap_at_refused(3, false));
        assert!(mw_tap_radius_refused(10.0, 20.0, 100.0));
        assert!(mw_tap_radius_refused(109.0, 20.0, 100.0));
        assert!(!mw_tap_radius_refused(108.0, 20.0, 100.0));
        assert!(mw_tap_offset_refused(2.71));
        assert!(!mw_tap_offset_refused(2.7));
        assert!(!mw_tap_exact_refused(2.58));
        // Dart's 0.58 threshold is unreachable: distance to the nearest
        // integer never exceeds 0.5. Preserved as-is.
        assert!(!mw_tap_exact_refused(2.59));
        assert_eq!(mw_tap_index(-1.0, 5), 4);
        assert_eq!(mw_short_split_code(15, 3), 0);
        assert_eq!(mw_short_split_code(16, 3), 1);
        assert_eq!(mw_short_split_code(16, 0), 2);
        assert!(mw_item_visible(true, 1.35));
        assert!(!mw_item_visible(true, 1.36));
        assert!(mw_item_visible(false, 2.65));
        assert_eq!(mw_item_mask(false, true, false, false), 1 | 4);
        assert_eq!(mw_item_mask(true, false, true, true), 2 | 4);
        assert_eq!(mw_item_mask(true, false, true, false), 0);
        assert_eq!(mw_item_opacity(true, 2.0), 1.0);
        assert_eq!(mw_item_opacity(false, 0.0), 1.0);
        assert_eq!(mw_item_opacity(false, 10.0), 0.3);
        assert_eq!(mw_content_code(true, true, true, true), 0);
        assert_eq!(mw_content_code(false, true, true, true), 1);
        assert_eq!(mw_content_code(false, false, true, true), 2);
        assert_eq!(mw_content_code(false, false, true, false), 3);
        assert_eq!(mw_content_code(false, false, false, false), 4);
        assert_eq!(mw_max_height(true, 1000.0), 560.0);
        assert_eq!(mw_max_height(false, 400.0), 340.0);
        assert_eq!(mw_effort_ratio(-1, 8), 4.0 / 7.0);
        assert_eq!(mw_effort_ratio(7, 8), 1.0);
        assert_eq!(mw_level_index(0.0, 8), 0);
        assert_eq!(mw_level_index(1.0, 8), 7);
        assert_eq!(mw_level_index(2.0, 8), 7);
        assert_eq!(mw_slider_mask(0, 7), 1 | 4);
        assert_eq!(mw_slider_mask(7, 7), 2 | 8);
        assert_eq!(mw_slider_mask(3, 7), 15);
        let h = mw_hash(3, 1);
        assert!((0.0..1.0).contains(&h));
        assert_eq!(h, mw_hash(3, 1));
        assert_eq!(mw_scroll_delta(5.0, 3.0), -5.0);
        assert_eq!(mw_scroll_delta(3.0, 5.0), 5.0);
        assert_eq!(mw_painter_fill_code(true, true), 0);
        assert_eq!(mw_painter_fill_code(false, true), 1);
        assert_eq!(mw_painter_fill_code(false, false), 2);
        assert_eq!(mw_painter_opacity(0.0), 1.0);
        assert_eq!(mw_painter_opacity(10.0), 0.25);
    }
}
