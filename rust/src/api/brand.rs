//! Pure decisions from `nextgen/ui/brand.dart`.
//! Only flags/codes/counts cross; text/l10n/color/asset/key stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_logo_mask(dark: bool) -> i64 { if dark { 10 } else { 5 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_logo_shadow_alpha_permille(dark: bool) -> i64 { if dark { 100 } else { 70 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_logo_ring_alpha_permille() -> i64 { 450 }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_wordmark_palette_code(dark: bool) -> i64 { if dark { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_wordmark_exclude_semantics_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_mark_orientation_code(horizontal: bool) -> i64 { if horizontal { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_mark_gap_route(has_gap: bool) -> i64 { if has_gap { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_setup_header_code(height_lt_700: bool, max_width_ge_600: bool) -> i64 {
    if height_lt_700 { 0 } else if max_width_ge_600 { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_new_chat_brand_code(fits_stacked: bool, fits_compact: bool) -> i64 {
    if fits_stacked { 0 } else if fits_compact { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_mask(docked: bool) -> i64 { if docked { 1 } else { 14 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_vertical_padding_code(docked: bool) -> i64 { if docked { 40 } else { 28 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_max_width_code(docked: bool) -> i64 { if docked { 360 } else { 380 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_logo_size_code(docked: bool) -> i64 { if docked { 240 } else { 200 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_word_size_code(docked: bool) -> i64 { if docked { 80 } else { 56 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_gap_code(docked: bool) -> i64 { if docked { 30 } else { 24 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_spacer_code(docked: bool) -> i64 { if docked { 44 } else { 34 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_landing_branch_spacer_code(docked: bool) -> i64 { if docked { 14 } else { 10 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_recent_take_count(count: i64) -> i64 { count }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_recent_route(is_empty: bool) -> i64 { if is_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngbr_recent_divider_route(index: i64) -> i64 { if index > 0 { 1 } else { 0 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn brand_match_dart() {
        assert_eq!(ngbr_logo_mask(true), 10);
        assert_eq!(ngbr_logo_mask(false), 5);
        assert_eq!(ngbr_logo_shadow_alpha_permille(true), 100);
        assert_eq!(ngbr_logo_shadow_alpha_permille(false), 70);
        assert_eq!(ngbr_logo_ring_alpha_permille(), 450);
        assert_eq!(ngbr_wordmark_palette_code(true), 0);
        assert_eq!(ngbr_wordmark_palette_code(false), 1);
        assert_eq!(ngbr_wordmark_exclude_semantics_code(), 1);
        assert_eq!(ngbr_mark_orientation_code(true), 1);
        assert_eq!(ngbr_mark_orientation_code(false), 0);
        assert_eq!(ngbr_mark_gap_route(true), 1);
        assert_eq!(ngbr_mark_gap_route(false), 0);
        assert_eq!(ngbr_setup_header_code(true, true), 0);
        assert_eq!(ngbr_setup_header_code(true, false), 0);
        assert_eq!(ngbr_setup_header_code(false, true), 1);
        assert_eq!(ngbr_setup_header_code(false, false), 2);
        assert_eq!(ngbr_new_chat_brand_code(true, true), 0);
        assert_eq!(ngbr_new_chat_brand_code(false, true), 1);
        assert_eq!(ngbr_new_chat_brand_code(false, false), 2);
        assert_eq!(ngbr_landing_mask(true), 1);
        assert_eq!(ngbr_landing_mask(false), 14);
        assert_eq!(ngbr_landing_vertical_padding_code(true), 40);
        assert_eq!(ngbr_landing_vertical_padding_code(false), 28);
        assert_eq!(ngbr_landing_max_width_code(true), 360);
        assert_eq!(ngbr_landing_max_width_code(false), 380);
        assert_eq!(ngbr_landing_logo_size_code(true), 240);
        assert_eq!(ngbr_landing_logo_size_code(false), 200);
        assert_eq!(ngbr_landing_word_size_code(true), 80);
        assert_eq!(ngbr_landing_word_size_code(false), 56);
        assert_eq!(ngbr_landing_gap_code(true), 30);
        assert_eq!(ngbr_landing_gap_code(false), 24);
        assert_eq!(ngbr_landing_spacer_code(true), 44);
        assert_eq!(ngbr_landing_spacer_code(false), 34);
        assert_eq!(ngbr_landing_branch_spacer_code(true), 14);
        assert_eq!(ngbr_landing_branch_spacer_code(false), 10);
        assert_eq!(ngbr_recent_take_count(4), 4);
        assert_eq!(ngbr_recent_take_count(0), 0);
        assert_eq!(ngbr_recent_take_count(-1), -1);
        assert_eq!(ngbr_recent_route(true), 0);
        assert_eq!(ngbr_recent_route(false), 1);
        assert_eq!(ngbr_recent_divider_route(0), 0);
        assert_eq!(ngbr_recent_divider_route(1), 1);
        assert_eq!(ngbr_recent_divider_route(-1), 0);
    }
}
