//! Adaptive layout size class and platform capability plans.
//!
//! Dart keeps MediaQuery, TargetPlatform, and the original logic
//! as fallback. Only the pure classifications move.

/// Dart `adaptiveSizeClassOf` code: 0 compact, 1 medium,
/// 2 expanded. NaN comparisons are false in both languages,
/// so NaN width classifies compact exactly as Dart does.
#[flutter_rust_bridge::frb(sync)]
pub fn adaptive_size_class_code(width: f64, height: f64) -> i32 {
    if width >= 840.0 && height >= 480.0 {
        return 2;
    }
    if width >= 600.0 {
        return 1;
    }
    0
}

/// Dart platform capability bitmask for a TargetPlatform index
/// (0 android, 1 fuchsia, 2 iOS, 3 linux, 4 macOS, 5 windows):
/// 1 apple, 2 windows, 4 local notifications, 8 android
/// background work, 16 embedded mobile push, 32 hands-free wake
/// service. Unknown indexes decline with -1 to Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn platform_capability_mask(platform_index: i32) -> i32 {
    match platform_index {
        0 => 4 | 8 | 16 | 32,
        1 | 3 => 4,
        2 | 4 => 1 | 4,
        5 => 2 | 4,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn size_class_matches_dart() {
        assert_eq!(adaptive_size_class_code(599.0, 900.0), 0);
        assert_eq!(adaptive_size_class_code(600.0, 100.0), 1);
        assert_eq!(adaptive_size_class_code(840.0, 479.0), 1);
        assert_eq!(adaptive_size_class_code(840.0, 480.0), 2);
        assert_eq!(adaptive_size_class_code(f64::NAN, 900.0), 0);
        assert_eq!(adaptive_size_class_code(900.0, f64::NAN), 1);
    }

    #[test]
    fn capability_mask_matches_dart() {
        assert_eq!(platform_capability_mask(0), 60);
        assert_eq!(platform_capability_mask(2), 5);
        assert_eq!(platform_capability_mask(4), 5);
        assert_eq!(platform_capability_mask(5), 6);
        assert_eq!(platform_capability_mask(1), 4);
        assert_eq!(platform_capability_mask(3), 4);
        assert_eq!(platform_capability_mask(9), -1);
    }
}
