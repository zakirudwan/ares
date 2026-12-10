//! Pure decisions from `core/screens/memory_graph_screen.dart`. Only flags,
//! codes and counts cross; label/category/query, node id, profile/route,
//! memory content and provider secret values stay Dart. Raw (untrimmed)
//! emptiness for provider text and the missing mounted check in remove are
//! preserved exactly as the original.

#[flutter_rust_bridge::frb(sync)]
pub fn mg_bound_reuse(has_target: bool, is_current: bool) -> bool {
    has_target && is_current
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_stamp_bound(empty: bool, extreme: i64) -> i64 {
    if empty { 0 } else { extreme }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_cutoff(min: i64, max: i64, playback: i64) -> i64 {
    min + ((max as f64 - min as f64) * playback as f64 / 1000.0).round() as i64
}
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn mg_node_visible(
    layout_all: bool,
    kind_eq: bool,
    pinned_only: bool,
    node_pinned: bool,
    has_ts: bool,
    ts_le_cutoff: bool,
    query_empty: bool,
    label_match: bool,
    category_match: bool,
) -> bool {
    (layout_all || kind_eq)
        && (!pinned_only || node_pinned)
        && (!has_ts || ts_le_cutoff)
        && (query_empty || label_match || category_match)
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_play_tick_cancel(mounted: bool, playback: i64) -> bool {
    !mounted || playback >= 1000
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_playback_next(playback: i64) -> i64 {
    (playback + 50).clamp(0, 1000)
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_kind_code(is_skill: bool, is_memory: bool) -> i64 {
    if is_skill { 0 } else if is_memory { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_edit_proceed(save_true: bool, mounted: bool) -> bool {
    save_true && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_remove_proceed(agreed_true: bool) -> bool {
    agreed_true
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_provider_initial_code(is_secret: bool) -> i64 {
    if is_secret { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_provider_save_code(is_secret: bool, text_empty: bool, text_eq_value: bool) -> i64 {
    if is_secret {
        if text_empty { 0 } else { 1 }
    } else if text_eq_value || text_empty {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_field_helper_code(is_secret: bool, is_set: bool) -> i64 {
    if is_secret && is_set { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_error_code(is_workspace: bool, is_format: bool) -> i64 {
    if is_workspace { 0 } else if is_format { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_busy_disabled(busy: bool) -> bool {
    busy
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_layers_code(has_layers: bool, active_empty: bool) -> i64 {
    if !has_layers { 0 } else if active_empty { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_profile_fallback(has_profile: bool) -> bool {
    !has_profile
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_present_code(has: bool) -> i64 {
    if has { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_slider_value(playback: i64) -> f64 {
    playback as f64
}
#[flutter_rust_bridge::frb(sync)]
pub fn mg_chip_selected(eq: bool) -> bool {
    eq
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mg_decisions() {
        assert!(mg_bound_reuse(true, true));
        assert!(!mg_bound_reuse(true, false));
        assert!(!mg_bound_reuse(false, true));
        assert_eq!(mg_stamp_bound(true, 99), 0);
        assert_eq!(mg_stamp_bound(false, 99), 99);
        assert_eq!(mg_cutoff(0, 0, 1000), 0);
        assert_eq!(mg_cutoff(100, 200, 1000), 200);
        assert_eq!(mg_cutoff(100, 200, 0), 100);
        assert_eq!(mg_cutoff(0, 3, 500), 2); // 1.5 rounds half away from zero
        assert_eq!(mg_cutoff(0, 100, 1500), 150); // playback not clamped
        assert!(mg_node_visible(true, false, false, false, false, false, true, false, false));
        assert!(!mg_node_visible(false, false, false, false, false, false, true, false, false));
        assert!(!mg_node_visible(true, false, true, false, false, false, true, false, false));
        assert!(mg_node_visible(true, false, true, true, false, false, true, false, false));
        assert!(!mg_node_visible(true, false, false, false, true, false, true, false, false));
        assert!(!mg_node_visible(true, false, false, false, false, false, false, false, false));
        assert!(mg_node_visible(true, false, false, false, false, false, false, false, true));
        assert!(mg_play_tick_cancel(false, 0));
        assert!(mg_play_tick_cancel(true, 1000));
        assert!(!mg_play_tick_cancel(true, 999));
        assert_eq!(mg_playback_next(0), 50);
        assert_eq!(mg_playback_next(980), 1000);
        assert_eq!(mg_playback_next(-100), 0);
        assert_eq!(mg_kind_code(true, false), 0);
        assert_eq!(mg_kind_code(false, true), 1);
        assert_eq!(mg_kind_code(false, false), 2);
        assert!(mg_edit_proceed(true, true));
        assert!(!mg_edit_proceed(true, false));
        assert!(mg_remove_proceed(true));
        assert!(!mg_remove_proceed(false));
        assert_eq!(mg_provider_initial_code(true), 0);
        assert_eq!(mg_provider_initial_code(false), 1);
        assert_eq!(mg_provider_save_code(true, true, false), 0);
        assert_eq!(mg_provider_save_code(true, false, true), 1); // secret same still included
        assert_eq!(mg_provider_save_code(false, false, true), 0);
        assert_eq!(mg_provider_save_code(false, true, false), 0);
        assert_eq!(mg_provider_save_code(false, false, false), 1);
        assert_eq!(mg_field_helper_code(true, true), 0);
        assert_eq!(mg_field_helper_code(true, false), 1);
        assert_eq!(mg_field_helper_code(false, true), 1);
        assert_eq!(mg_error_code(true, false), 0);
        assert_eq!(mg_error_code(false, true), 1);
        assert_eq!(mg_error_code(false, false), 2);
        assert!(mg_busy_disabled(true));
        assert_eq!(mg_layers_code(false, true), 0);
        assert_eq!(mg_layers_code(true, true), 1);
        assert_eq!(mg_layers_code(true, false), 2);
        assert!(mg_profile_fallback(false));
        assert!(!mg_profile_fallback(true));
        assert_eq!(mg_present_code(true), 1);
        assert_eq!(mg_present_code(false), 0);
        assert_eq!(mg_slider_value(750), 750.0);
        assert!(mg_chip_selected(true));
    }
}
