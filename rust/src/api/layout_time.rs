//! Relative-time and layout plans from
//! `lib/core/utils/relative_time.dart`, `responsive.dart`, and
//! `above_composer.dart`.
//!
//! Widgets, MediaQuery, and date formatting stay Dart; Dart keeps
//! the original logic as fallback.

/// Dart `formatRelativeTime` plan from epoch milliseconds:
/// `[-1]` decline, `[0,0]` now, `[1,minutes]`, `[2,hours]`,
/// `[3,days]`, `[4,0]` Dart formats the activity day/month.
/// Dart `Duration.inMinutes` truncates toward zero.
#[flutter_rust_bridge::frb(sync)]
pub fn relative_time_plan(now_ms: f64, activity_ms: f64) -> Vec<i32> {
    if !now_ms.is_finite() || !activity_ms.is_finite() {
        return vec![-1];
    }
    let elapsed_ms = now_ms - activity_ms;
    let minutes = (elapsed_ms / 60_000.0).trunc();
    if minutes < 1.0 {
        return vec![0, 0];
    }
    let hours = (elapsed_ms / 3_600_000.0).trunc();
    if hours < 1.0 {
        return vec![1, minutes as i32];
    }
    let days = (elapsed_ms / 86_400_000.0).trunc();
    if days < 1.0 {
        return vec![2, hours as i32];
    }
    if days < 7.0 {
        return vec![3, days as i32];
    }
    vec![4, 0]
}

/// Dart `Responsive.isTablet` on a width.
#[flutter_rust_bridge::frb(sync)]
pub fn layout_is_tablet(width: f64) -> bool {
    width >= 600.0
}

/// Dart `Responsive.gridColumns` on a width.
#[flutter_rust_bridge::frb(sync)]
pub fn layout_grid_columns(width: f64) -> i32 {
    if width >= 1200.0 {
        4
    } else if width >= 900.0 {
        3
    } else if width >= 600.0 {
        2
    } else {
        1
    }
}

/// Dart `aboveComposerMaxHeight` arithmetic. `with_keyboard` is
/// only read when `has_with_keyboard`. NaN input returns NaN so
/// Dart falls back (Dart `math.max` propagates NaN, Rust does not).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn above_composer_height_plan(
    available: f64,
    fraction: f64,
    has_with_keyboard: bool,
    with_keyboard: f64,
    media_height: f64,
    media_keyboard: f64,
    view_keyboard: f64,
    padding_top: f64,
) -> f64 {
    let inputs = [
        available,
        fraction,
        with_keyboard,
        media_height,
        media_keyboard,
        view_keyboard,
        padding_top,
    ];
    if inputs.iter().any(|value| value.is_nan()) {
        return f64::NAN;
    }
    let keyboard = media_keyboard.max(view_keyboard);
    let height = if available.is_finite() {
        available
    } else {
        (media_height - keyboard - padding_top).max(0.0)
    };
    height
        * if keyboard > 0.0 {
            if has_with_keyboard {
                with_keyboard
            } else {
                fraction
            }
        } else {
            fraction
        }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn relative_time_matches_dart() {
        let now = 1_000_000_000_000.0;
        assert_eq!(relative_time_plan(now, now - 30_000.0), vec![0, 0]);
        assert_eq!(relative_time_plan(now, now + 90_000.0), vec![0, 0]);
        assert_eq!(relative_time_plan(now, now - 5.0 * 60_000.0), vec![1, 5]);
        assert_eq!(relative_time_plan(now, now - 3.0 * 3_600_000.0), vec![2, 3]);
        assert_eq!(relative_time_plan(now, now - 2.0 * 86_400_000.0), vec![3, 2]);
        assert_eq!(relative_time_plan(now, now - 9.0 * 86_400_000.0), vec![4, 0]);
        assert_eq!(relative_time_plan(f64::NAN, now), vec![-1]);
    }

    #[test]
    fn layout_matches_dart() {
        assert!(!layout_is_tablet(599.0));
        assert!(layout_is_tablet(600.0));
        assert_eq!(layout_grid_columns(500.0), 1);
        assert_eq!(layout_grid_columns(600.0), 2);
        assert_eq!(layout_grid_columns(900.0), 3);
        assert_eq!(layout_grid_columns(1200.0), 4);
        assert_eq!(layout_grid_columns(f64::NAN), 1);
        assert_eq!(
            above_composer_height_plan(400.0, 0.5, false, 0.0, 800.0, 0.0, 0.0, 24.0),
            200.0
        );
        assert_eq!(
            above_composer_height_plan(
                f64::INFINITY,
                0.5,
                true,
                0.25,
                800.0,
                100.0,
                300.0,
                24.0
            ),
            119.0
        );
        assert!(above_composer_height_plan(
            f64::NAN,
            0.5,
            false,
            0.0,
            800.0,
            0.0,
            0.0,
            24.0
        )
        .is_nan());
    }
}
