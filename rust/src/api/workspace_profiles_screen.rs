//! Pure decisions from `core/screens/workspace_profiles_screen.dart`.
//! Only flags/codes/counts cross; names/labels/urls/errors/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn wpr_account_code(is_current: bool) -> i64 { if is_current { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_rebind_code(owner_equal: bool, route_equal: bool) -> i64 {
    if owner_equal && route_equal { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_select_guard_code(target_current: bool, connection_id_equal: bool, base_url_equal: bool) -> i64 {
    if target_current && connection_id_equal && base_url_equal { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_remembered_code(mounted: bool, remembered_present: bool) -> i64 {
    if mounted && remembered_present { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_styles_code(mounted: bool) -> i64 { if mounted { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_route_subtitle_code(profile_present: bool) -> i64 {
    if profile_present { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_future_code(done: bool, has_error: bool) -> i64 {
    if !done { 0 } else if has_error { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_error_code(denied: bool, unsupported: bool, stale: bool, mismatch: bool, insecure: bool) -> i64 {
    if denied { 0 } else if unsupported { 1 } else if stale || mismatch { 2 } else if insecure { 3 } else { 4 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_body_code(settings_present: bool) -> i64 { if settings_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_item_count(names_len: i64) -> i64 { names_len + 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_item_code(index: i64, names_len: i64) -> i64 {
    if index == names_len { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_profile_subtitle_code(description_len: i64) -> i64 {
    if description_len > 0 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_create_code(new_name_present: bool, mounted: bool) -> i64 {
    if new_name_present && mounted { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_create_done_code(mounted: bool) -> i64 { if mounted { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wpr_create_error_code(mounted: bool) -> i64 { if mounted { 0 } else { 1 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn workspace_profiles_screen_decisions() {
        assert_eq!(wpr_account_code(true), 0); assert_eq!(wpr_account_code(false), 1);
        assert_eq!(wpr_rebind_code(true, true), 0);
        assert_eq!(wpr_rebind_code(false, true), 1);
        assert_eq!(wpr_rebind_code(true, false), 1);
        assert_eq!(wpr_rebind_code(false, false), 1);
        assert_eq!(wpr_select_guard_code(true, true, true), 0);
        assert_eq!(wpr_select_guard_code(false, true, true), 1);
        assert_eq!(wpr_select_guard_code(true, false, true), 1);
        assert_eq!(wpr_select_guard_code(true, true, false), 1);
        assert_eq!(wpr_select_guard_code(false, false, false), 1);
        assert_eq!(wpr_remembered_code(true, true), 0);
        assert_eq!(wpr_remembered_code(false, true), 1);
        assert_eq!(wpr_remembered_code(true, false), 1);
        assert_eq!(wpr_styles_code(true), 0); assert_eq!(wpr_styles_code(false), 1);
        assert_eq!(wpr_route_subtitle_code(false), 0);
        assert_eq!(wpr_route_subtitle_code(true), 1);
        assert_eq!(wpr_future_code(false, true), 0);
        assert_eq!(wpr_future_code(false, false), 0);
        assert_eq!(wpr_future_code(true, true), 1);
        assert_eq!(wpr_future_code(true, false), 2);
        assert_eq!(wpr_error_code(true, false, false, false, false), 0);
        assert_eq!(wpr_error_code(false, true, false, false, false), 1);
        assert_eq!(wpr_error_code(false, false, true, false, false), 2);
        assert_eq!(wpr_error_code(false, false, false, true, false), 2);
        assert_eq!(wpr_error_code(false, false, false, false, true), 3);
        assert_eq!(wpr_error_code(false, false, false, false, false), 4);
        assert_eq!(wpr_body_code(true), 0); assert_eq!(wpr_body_code(false), 1);
        assert_eq!(wpr_item_count(0), 1); assert_eq!(wpr_item_count(3), 4);
        assert_eq!(wpr_item_code(2, 3), 1); assert_eq!(wpr_item_code(3, 3), 0);
        assert_eq!(wpr_item_code(4, 3), 1); assert_eq!(wpr_item_code(0, 0), 0);
        assert_eq!(wpr_profile_subtitle_code(0), 0);
        assert_eq!(wpr_profile_subtitle_code(1), 1);
        assert_eq!(wpr_create_code(true, true), 0);
        assert_eq!(wpr_create_code(false, true), 1);
        assert_eq!(wpr_create_code(true, false), 1);
        assert_eq!(wpr_create_done_code(true), 0); assert_eq!(wpr_create_done_code(false), 1);
        assert_eq!(wpr_create_error_code(true), 0); assert_eq!(wpr_create_error_code(false), 1);
    }
}
