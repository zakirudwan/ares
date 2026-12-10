//! Pure decisions from `model_settings_controller.dart`.
//! Only flags and counts cross; provider, model, task, effort, endpoint,
//! message and fallback content stay in Dart.

/// Any of the four loads still running.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_loading(main: bool, catalog: bool, aux: bool, fallback: bool) -> bool {
    main || catalog || aux || fallback
}
/// Endpoint only here when route unverified or flagged only-here.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_endpoint_only_here(route_verified: bool, only_here: bool) -> bool {
    !route_verified || only_here
}
/// Main model change allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_can_change_main(
    disposed: bool,
    saving: bool,
    main_loading: bool,
    main_failed: bool,
    main_present: bool,
    catalog_present: bool,
    endpoint_only_here: bool,
) -> bool {
    !disposed
        && !saving
        && !main_loading
        && !main_failed
        && main_present
        && catalog_present
        && !endpoint_only_here
}
/// Fallback edit allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_can_edit_fallbacks(
    disposed: bool,
    saving: bool,
    loading: bool,
    failed: bool,
    present: bool,
) -> bool {
    !disposed && !saving && !loading && !failed && present
}
/// Aux edit allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_can_edit_aux(
    disposed: bool,
    saving: bool,
    loading: bool,
    failed: bool,
    present: bool,
) -> bool {
    !disposed && !saving && !loading && !failed && present
}
/// Dirty by length alone: saved present and lengths differ, or saved
/// absent is never dirty by length. Code: 0 check entries, 1 dirty,
/// 2 clean. Dart compares entries only on code 0.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_fallback_dirty_code(saved_present: bool, same_length: bool) -> i64 {
    if !saved_present {
        2
    } else if !same_length {
        1
    } else {
        0
    }
}
/// Fallback locked by metadata or unassignable provider.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_fallback_locked(
    has_metadata: bool,
    catalog_present: bool,
    assignable_contains: bool,
) -> bool {
    has_metadata || (catalog_present && !assignable_contains)
}
/// Generation still alive.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_alive(disposed: bool, generation_equal: bool) -> bool {
    !disposed && generation_equal
}
/// Load blocked while saving or disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_load_blocked(saving: bool, disposed: bool) -> bool {
    saving || disposed
}
/// Route verified when present and provider and model match.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_route_verified(route_present: bool, provider_equal: bool, model_equal: bool) -> bool {
    route_present && provider_equal && model_equal
}
/// Set-main allowed when changeable and assignable.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_set_main_allowed(can_change: bool, can_assign: bool) -> bool {
    can_change && can_assign
}
/// Readback matches requested provider and model.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_readback_match(provider_equal: bool, model_equal: bool) -> bool {
    provider_equal && model_equal
}
/// Main save clean only on match without endpoint-only-here.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_main_save_clean(matches: bool, endpoint_only_here: bool) -> bool {
    matches && !endpoint_only_here
}
/// Aux auto reset: auto provider with empty model.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_aux_auto(provider_auto: bool, model_empty: bool) -> bool {
    provider_auto && model_empty
}
/// Aux route unchanged.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_aux_unchanged(current_present: bool, provider_equal: bool, model_equal: bool) -> bool {
    current_present && provider_equal && model_equal
}
/// Aux write allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_aux_write_allowed(
    can_edit: bool,
    current_present: bool,
    endpoint: bool,
    auto: bool,
    unchanged: bool,
    can_assign: bool,
) -> bool {
    can_edit && current_present && !endpoint && (auto || unchanged || can_assign)
}
/// Refusal code: 0 none, 1 needs confirmation, 2 failed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_refusal_code(
    ok: bool,
    confirmed: bool,
    confirm_required: bool,
    message_nonempty: bool,
) -> i64 {
    if ok {
        0
    } else if !confirmed && confirm_required && message_nonempty {
        1
    } else {
        2
    }
}
/// Aux saved confirmed by readback.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_aux_saved(
    saved_present: bool,
    provider_equal: bool,
    model_equal: bool,
    set_effort: bool,
    effort_equal: bool,
) -> bool {
    saved_present && provider_equal && model_equal && (!set_effort || effort_equal)
}
/// Add fallback allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_add_fallback_allowed(can_edit: bool, can_assign: bool, duplicate: bool) -> bool {
    can_edit && can_assign && !duplicate
}
/// Index inside list bounds.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_index_in_range(index: i64, length: i64) -> bool {
    index >= 0 && index < length
}
/// Replace fallback allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_replace_fallback_allowed(
    can_edit: bool,
    in_range: bool,
    locked: bool,
    can_assign: bool,
    duplicate_other: bool,
    same: bool,
) -> bool {
    can_edit && in_range && !locked && can_assign && !duplicate_other && !same
}
/// Move fallback allowed for index shifted by delta within length.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_move_fallback_allowed(can_edit: bool, index: i64, by: i64, length: i64) -> bool {
    let to = index + by;
    can_edit && index >= 0 && index < length && to >= 0 && to < length
}
/// Save fallbacks allowed when editable and none incomplete.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_save_fallbacks_allowed(can_edit: bool, any_incomplete: bool) -> bool {
    can_edit && !any_incomplete
}
/// Effort write allowed when row present and effort supported.
#[flutter_rust_bridge::frb(sync)]
pub fn ms_effort_write_allowed(row_present: bool, effort_supported: bool) -> bool {
    row_present && effort_supported
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(ms_loading(false, false, true, false));
        assert!(!ms_loading(false, false, false, false));
        assert!(ms_endpoint_only_here(false, false));
        assert!(!ms_endpoint_only_here(true, false));
        assert!(ms_can_change_main(false, false, false, false, true, true, false));
        assert!(!ms_can_change_main(false, true, false, false, true, true, false));
        assert!(ms_can_edit_fallbacks(false, false, false, false, true));
        assert!(!ms_can_edit_aux(true, false, false, false, true));
        assert_eq!(ms_fallback_dirty_code(false, false), 2);
        assert_eq!(ms_fallback_dirty_code(true, false), 1);
        assert_eq!(ms_fallback_dirty_code(true, true), 0);
        assert!(ms_fallback_locked(false, true, false));
        assert!(!ms_fallback_locked(false, false, false));
        assert!(ms_alive(false, true));
        assert!(ms_load_blocked(true, false));
        assert!(ms_route_verified(true, true, true));
        assert!(!ms_route_verified(false, true, true));
        assert!(ms_set_main_allowed(true, true));
        assert!(ms_readback_match(true, true));
        assert!(!ms_main_save_clean(true, true));
        assert!(ms_aux_auto(true, true));
        assert!(ms_aux_unchanged(true, true, true));
        assert!(ms_aux_write_allowed(true, true, false, true, false, false));
        assert!(!ms_aux_write_allowed(true, true, true, true, false, true));
        assert_eq!(ms_refusal_code(true, false, false, false), 0);
        assert_eq!(ms_refusal_code(false, false, true, true), 1);
        assert_eq!(ms_refusal_code(false, true, true, true), 2);
        assert!(ms_aux_saved(true, true, true, true, true));
        assert!(!ms_aux_saved(true, true, true, true, false));
        assert!(ms_add_fallback_allowed(true, true, false));
        assert!(ms_index_in_range(1, 3));
        assert!(!ms_index_in_range(3, 3));
        assert!(ms_replace_fallback_allowed(true, true, false, true, false, false));
        assert!(!ms_replace_fallback_allowed(true, true, true, true, false, false));
        assert!(ms_move_fallback_allowed(true, 0, 1, 3));
        assert!(!ms_move_fallback_allowed(true, 2, 1, 3));
        assert!(ms_save_fallbacks_allowed(true, false));
        assert!(ms_effort_write_allowed(true, true));
    }
}
