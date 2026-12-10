//! Pure decisions from `core/widgets/media_artifact_card.dart`.
//! Only flags/codes/counts cross; path/filename/bytes/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mac_share_throw(feedback_present: bool) -> bool { feedback_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_open_proceed(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_owner_accepts(mounted: bool, identity_mode: bool, identity_eq: bool, client_eq: bool, client_present: bool, contains: bool) -> bool { mounted && (if identity_mode { identity_eq } else { client_eq }) && client_present && contains }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_existing_return(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_contains_match(path_eq: bool, filename_eq: bool) -> bool { path_eq && filename_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_detach_apply(identical: bool) -> bool { identical }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_release_route_present(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_remove_route(navigator_present: bool, navigator_mounted: bool, route_active: bool) -> bool { navigator_present && navigator_mounted && route_active }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_source_changed(identity_mode: bool, identity_neq: bool, client_neq: bool) -> bool { if identity_mode { identity_neq } else { client_neq } }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_scope_release(source_changed: bool, client_null: bool, controller_not_contains: bool) -> bool { source_changed || client_null || controller_not_contains }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_authority_release(validity: bool) -> bool { !validity }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_authority_setstate(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_owner_current(validity: bool, check: bool) -> bool { validity && check }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_changed_setstate(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_card_recreate(path_neq: bool, filename_neq: bool, source_changed: bool, validity_neq: bool) -> bool { path_neq || filename_neq || source_changed || validity_neq }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_open_guard(opening: bool) -> bool { opening }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_open_abort(mounted: bool, identical: bool, active: bool, bytes_present: bool) -> bool { !mounted || !identical || !active || !bytes_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_after_push_abort(mounted: bool, identical: bool, active: bool) -> bool { !mounted || !identical || !active }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_finally_reset(mounted: bool, identical: bool, active: bool) -> bool { mounted && identical && active }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_icon_code(is_image_asset: bool, is_video: bool, is_audio: bool, is_pdf: bool) -> i64 { if is_image_asset { 0 } else if is_video { 1 } else if is_audio { 2 } else if is_pdf { 3 } else { 4 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_large_branch_code(streaming: bool, progress_present: bool) -> i64 { if !streaming { 0 } else if progress_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_large_mb(received: i64) -> i64 { received / (1024 * 1024) }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_image_shown(is_image: bool, bytes_present: bool) -> bool { is_image && bytes_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_audio_shown(is_audio: bool) -> bool { is_audio }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_tap_enabled(opening: bool) -> bool { !opening }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_leading_loading(loading: bool, acting: bool) -> bool { loading || acting }
#[flutter_rust_bridge::frb(sync)]
pub fn mac_subtitle_code(large_present: bool, feedback_present: bool, bytes_present: bool) -> i64 { if large_present { 0 } else if feedback_present { 1 } else if bytes_present { 2 } else { 3 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mac_decisions() {
        assert!(mac_share_throw(true)); assert!(!mac_share_throw(false));
        assert!(mac_open_proceed(true)); assert!(!mac_open_proceed(false));
        assert!(mac_owner_accepts(true,true,true,false,true,true));
        assert!(!mac_owner_accepts(true,true,false,true,true,true));
        assert!(mac_owner_accepts(true,false,false,true,true,true));
        assert!(!mac_owner_accepts(false,false,false,true,true,true));
        assert!(!mac_owner_accepts(true,false,false,true,false,true));
        assert!(!mac_owner_accepts(true,false,false,true,true,false));
        assert!(mac_existing_return(true)); assert!(!mac_existing_return(false));
        assert!(mac_contains_match(true,true)); assert!(!mac_contains_match(true,false)); assert!(!mac_contains_match(false,true));
        assert!(mac_detach_apply(true)); assert!(!mac_detach_apply(false));
        assert!(mac_release_route_present(true)); assert!(!mac_release_route_present(false));
        assert!(mac_remove_route(true,true,true)); assert!(!mac_remove_route(false,true,true)); assert!(!mac_remove_route(true,false,true)); assert!(!mac_remove_route(true,true,false));
        assert!(mac_source_changed(true,true,false)); assert!(!mac_source_changed(true,false,true)); assert!(mac_source_changed(false,true,true)); assert!(!mac_source_changed(false,true,false));
        assert!(mac_scope_release(true,false,false)); assert!(mac_scope_release(false,true,false)); assert!(mac_scope_release(false,false,true)); assert!(!mac_scope_release(false,false,false));
        assert!(mac_authority_release(false)); assert!(!mac_authority_release(true));
        assert!(mac_authority_setstate(true)); assert!(!mac_authority_setstate(false));
        assert!(mac_owner_current(true,true)); assert!(!mac_owner_current(false,true)); assert!(!mac_owner_current(true,false));
        assert!(mac_changed_setstate(true)); assert!(!mac_changed_setstate(false));
        assert!(mac_card_recreate(true,false,false,false)); assert!(mac_card_recreate(false,true,false,false)); assert!(mac_card_recreate(false,false,true,false)); assert!(mac_card_recreate(false,false,false,true)); assert!(!mac_card_recreate(false,false,false,false));
        assert!(mac_open_guard(true)); assert!(!mac_open_guard(false));
        assert!(!mac_open_abort(true,true,true,true)); assert!(mac_open_abort(false,true,true,true)); assert!(mac_open_abort(true,false,true,true)); assert!(mac_open_abort(true,true,false,true)); assert!(mac_open_abort(true,true,true,false));
        assert!(!mac_after_push_abort(true,true,true)); assert!(mac_after_push_abort(false,true,true)); assert!(mac_after_push_abort(true,false,true)); assert!(mac_after_push_abort(true,true,false));
        assert!(mac_finally_reset(true,true,true)); assert!(!mac_finally_reset(false,true,true)); assert!(!mac_finally_reset(true,false,true)); assert!(!mac_finally_reset(true,true,false));
        assert_eq!(mac_icon_code(true,true,true,true),0); assert_eq!(mac_icon_code(false,true,true,true),1); assert_eq!(mac_icon_code(false,false,true,true),2); assert_eq!(mac_icon_code(false,false,false,true),3); assert_eq!(mac_icon_code(false,false,false,false),4);
        assert_eq!(mac_large_branch_code(false,true),0); assert_eq!(mac_large_branch_code(true,true),1); assert_eq!(mac_large_branch_code(true,false),2);
        assert_eq!(mac_large_mb(0),0); assert_eq!(mac_large_mb(1048575),0); assert_eq!(mac_large_mb(1048576),1); assert_eq!(mac_large_mb(3145728),3);
        assert!(mac_image_shown(true,true)); assert!(!mac_image_shown(false,true)); assert!(!mac_image_shown(true,false));
        assert!(mac_audio_shown(true)); assert!(!mac_audio_shown(false));
        assert!(mac_tap_enabled(false)); assert!(!mac_tap_enabled(true));
        assert!(mac_leading_loading(true,false)); assert!(mac_leading_loading(false,true)); assert!(!mac_leading_loading(false,false));
        assert_eq!(mac_subtitle_code(true,true,true),0); assert_eq!(mac_subtitle_code(false,true,true),1); assert_eq!(mac_subtitle_code(false,false,true),2); assert_eq!(mac_subtitle_code(false,false,false),3);
    }
}
