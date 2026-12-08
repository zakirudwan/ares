//! Presentation-chrome and shared-attachment preparer decisions. Dart keeps
//! widgets, scopes, file I/O, draft services and originals as fallback.

/// Chrome bitmask: 1 = radio bar, 2 = pet companion, 4 = celebration
/// hearts. No host, or neither pet nor (non-compact) radio, shows nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn chrome_plan(has_host: bool, pet: bool, radio: bool, compact: bool, unread: bool) -> i32 {
    if !has_host {
        return 0;
    }
    let radio = radio && !compact;
    if !pet && !radio {
        return 0;
    }
    let mut plan = 0;
    if radio {
        plan |= 1;
    }
    if pet {
        plan |= 2;
        if unread {
            plan |= 4;
        }
    }
    plan
}

/// Compact-pane radio tool is offered only when a radio exists and is on.
#[flutter_rust_bridge::frb(sync)]
pub fn chrome_compact_radio_code(has_radio: bool, enabled: bool) -> i32 {
    i32::from(has_radio && enabled)
}

/// Shared-file preparation route: 1 = image pipeline, 2 = generic file.
#[flutter_rust_bridge::frb(sync)]
pub fn shared_route_code(is_image: bool) -> i32 {
    if is_image { 1 } else { 2 }
}

/// On failure every already-prepared draft is cleaned up, then rethrown:
/// 1 = clean up and rethrow, 0 = nothing to clean, still rethrow.
#[flutter_rust_bridge::frb(sync)]
pub fn shared_cleanup_code(prepared: i32) -> i32 {
    i32::from(prepared > 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chrome_decisions_match_dart() {
        assert_eq!(chrome_plan(false, true, true, false, true), 0);
        assert_eq!(chrome_plan(true, false, false, false, true), 0);
        assert_eq!(chrome_plan(true, false, true, true, false), 0);
        assert_eq!(chrome_plan(true, true, true, false, true), 7);
        assert_eq!(chrome_plan(true, true, true, true, false), 2);
        assert_eq!(chrome_plan(true, false, true, false, true), 1);
        assert_eq!(chrome_compact_radio_code(true, true), 1);
        assert_eq!(chrome_compact_radio_code(true, false), 0);
        assert_eq!(chrome_compact_radio_code(false, true), 0);
    }

    #[test]
    fn preparer_decisions_match_dart() {
        assert_eq!(shared_route_code(true), 1);
        assert_eq!(shared_route_code(false), 2);
        assert_eq!(shared_cleanup_code(0), 0);
        assert_eq!(shared_cleanup_code(3), 1);
    }
}
