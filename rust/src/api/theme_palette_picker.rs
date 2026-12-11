//! Pure decisions from `core/widgets/theme_palette_picker.dart`.
//! Only flags/codes/counts cross; label/l10n/color/name stay Dart.
//! Enum index contract: palette gold=0..cyan=9, mode system=0, light=1, dark=2.

#[flutter_rust_bridge::frb(sync)]
pub fn tpp_palette_label_code(palette_index: i64) -> i64 {
    palette_index
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_semantics_selected_code(is_selected: bool) -> i64 {
    if is_selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_material_color_code(is_selected: bool) -> i64 {
    if is_selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_border_color_code(is_selected: bool) -> i64 {
    if is_selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_border_width_code(is_selected: bool) -> i64 {
    if is_selected { 2 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_check_icon_code(is_selected: bool) -> i64 {
    if is_selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_label_color_code(is_selected: bool) -> i64 {
    if is_selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_label_weight_code(is_selected: bool) -> i64 {
    if is_selected { 700 } else { 500 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_palette_error_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_palette_finally_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_palette_on_changed_code(has_on_changed: bool) -> i64 {
    if has_on_changed { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_icon_code(mode_index: i64) -> i64 {
    mode_index
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_label_code(mode_index: i64) -> i64 {
    mode_index
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_selected_code(is_selected: bool) -> i64 {
    if is_selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_checkmark_code() -> i64 {
    0
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_error_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_finally_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tpp_mode_on_changed_code(has_on_changed: bool) -> i64 {
    if has_on_changed { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn theme_palette_picker_decisions() {
        assert_eq!(tpp_palette_label_code(0), 0);
        assert_eq!(tpp_palette_label_code(9), 9);
        assert_eq!(tpp_semantics_selected_code(true), 1);
        assert_eq!(tpp_semantics_selected_code(false), 0);
        assert_eq!(tpp_material_color_code(true), 1);
        assert_eq!(tpp_material_color_code(false), 0);
        assert_eq!(tpp_border_color_code(true), 1);
        assert_eq!(tpp_border_color_code(false), 0);
        assert_eq!(tpp_border_width_code(true), 2);
        assert_eq!(tpp_border_width_code(false), 1);
        assert_eq!(tpp_check_icon_code(true), 1);
        assert_eq!(tpp_check_icon_code(false), 0);
        assert_eq!(tpp_label_color_code(true), 1);
        assert_eq!(tpp_label_color_code(false), 0);
        assert_eq!(tpp_label_weight_code(true), 700);
        assert_eq!(tpp_label_weight_code(false), 500);
        assert_eq!(tpp_palette_error_code(true), 1);
        assert_eq!(tpp_palette_error_code(false), 0);
        assert_eq!(tpp_palette_finally_code(true), 1);
        assert_eq!(tpp_palette_finally_code(false), 0);
        assert_eq!(tpp_palette_on_changed_code(true), 1);
        assert_eq!(tpp_palette_on_changed_code(false), 0);
        assert_eq!(tpp_mode_icon_code(0), 0);
        assert_eq!(tpp_mode_icon_code(2), 2);
        assert_eq!(tpp_mode_label_code(1), 1);
        assert_eq!(tpp_mode_label_code(2), 2);
        assert_eq!(tpp_mode_selected_code(true), 1);
        assert_eq!(tpp_mode_selected_code(false), 0);
        assert_eq!(tpp_mode_checkmark_code(), 0);
        assert_eq!(tpp_mode_error_code(true), 1);
        assert_eq!(tpp_mode_error_code(false), 0);
        assert_eq!(tpp_mode_finally_code(true), 1);
        assert_eq!(tpp_mode_finally_code(false), 0);
        assert_eq!(tpp_mode_on_changed_code(true), 1);
        assert_eq!(tpp_mode_on_changed_code(false), 0);
    }
}
