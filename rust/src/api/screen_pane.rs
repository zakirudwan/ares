//! Recording screen-awake and pane-visibility decision plans.
//!
//! MethodChannel, owner uuid and widgets stay in Dart.

/// 0 no-op, 1 send enabled true, 2 send enabled false.
/// platform_index follows TargetPlatform order, android is 0.
#[flutter_rust_bridge::frb(sync)]
pub fn recording_awake_plan(
    is_web: bool,
    platform_index: i32,
    current: bool,
    requested: bool,
) -> i32 {
    if is_web || platform_index != 0 || current == requested {
        0
    } else if requested {
        1
    } else {
        2
    }
}

/// 1 when pane visibility changed and listeners must be notified.
#[flutter_rust_bridge::frb(sync)]
pub fn pane_notify_code(old_active: bool, new_active: bool) -> i32 {
    i32::from(old_active != new_active)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn awake_plan_matches_dart_guards() {
        assert_eq!(recording_awake_plan(true, 0, false, true), 0);
        assert_eq!(recording_awake_plan(false, 2, false, true), 0);
        assert_eq!(recording_awake_plan(false, 0, true, true), 0);
        assert_eq!(recording_awake_plan(false, 0, false, true), 1);
        assert_eq!(recording_awake_plan(false, 0, true, false), 2);
        assert_eq!(pane_notify_code(true, true), 0);
        assert_eq!(pane_notify_code(true, false), 1);
    }
}
