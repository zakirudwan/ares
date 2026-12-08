//! Keyboard height and chrome-fold plans.
//!
//! MediaQuery and View stay in Dart with the original logic
//! as fallback. Only the height choice and fold thresholds
//! move.

/// Dart `keyboardHeightOf`: the local bottom inset when
/// positive, else the view inset scaled by device pixel
/// ratio, else zero. NaN comparisons fall through exactly
/// as in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn keyboard_height_plan(
    local_bottom: f64,
    has_view: bool,
    view_insets_bottom: f64,
    device_pixel_ratio: f64,
) -> f64 {
    if local_bottom > 0.0 {
        return local_bottom;
    }
    if !has_view || device_pixel_ratio <= 0.0 {
        return 0.0;
    }
    view_insets_bottom / device_pixel_ratio
}

/// Fold mask while typing, by room above the keyboard:
/// bit 1 workspace strip under 480, bit 2 workspace bar
/// under 280, bit 4 chat chrome under 440, bit 8 composer
/// status under 200. Not typing folds nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn keyboard_fold_mask(typing: bool, room: f64) -> i32 {
    if !typing {
        return 0;
    }
    let mut mask = 0;
    if room < 480.0 {
        mask |= 1;
    }
    if room < 280.0 {
        mask |= 2;
    }
    if room < 440.0 {
        mask |= 4;
    }
    if room < 200.0 {
        mask |= 8;
    }
    mask
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keyboard_room_matches_dart() {
        assert_eq!(keyboard_height_plan(120.0, true, 300.0, 2.0), 120.0);
        assert_eq!(keyboard_height_plan(0.0, false, 300.0, 2.0), 0.0);
        assert_eq!(keyboard_height_plan(0.0, true, 300.0, 0.0), 0.0);
        assert_eq!(keyboard_height_plan(-5.0, true, 300.0, 2.0), 150.0);
        assert!(keyboard_height_plan(f64::NAN, true, 300.0, f64::NAN).is_nan());
        assert_eq!(keyboard_fold_mask(false, 100.0), 0);
        assert_eq!(keyboard_fold_mask(true, 500.0), 0);
        assert_eq!(keyboard_fold_mask(true, 479.0), 1);
        assert_eq!(keyboard_fold_mask(true, 439.0), 1 | 4);
        assert_eq!(keyboard_fold_mask(true, 279.0), 1 | 2 | 4);
        assert_eq!(keyboard_fold_mask(true, 199.0), 1 | 2 | 4 | 8);
        assert_eq!(keyboard_fold_mask(true, f64::NAN), 0);
    }
}
