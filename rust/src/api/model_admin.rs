//! Pure decisions from `model_admin_screen.dart`. Only flags and codes
//! cross the bridge; ids, names, content and secrets stay in Dart.

/// Preset row mask: -1 no row, bit0 effort kept, bit1 fast kept.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_preset_row_mask(row_is_map: bool, effort_valid: bool, fast_is_bool: bool) -> i64 {
    if !row_is_map {
        -1
    } else {
        (if effort_valid { 1 } else { 0 }) + (if fast_is_bool { 2 } else { 0 })
    }
}

/// Stored preset include mask: bit0 effort, bit1 fast.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_preset_include_mask(effort_present: bool, fast_present: bool) -> i64 {
    (if effort_present { 1 } else { 0 }) + (if fast_present { 2 } else { 0 })
}

/// Slot enabled uses the default when absent.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_slot_enabled_default(base_present: bool, enabled_present: bool) -> bool {
    !base_present || !enabled_present
}

/// Keep current selection: keep, first, none.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_keep_or_first_code(current_in_list: bool, list_empty: bool) -> i64 {
    if current_in_list {
        0
    } else if list_empty {
        2
    } else {
        1
    }
}

/// Mixture preset source: mixture itself, named preset.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_mixture_source_code(
    presets_is_map: bool,
    active_present: bool,
    preset_is_map: bool,
) -> i64 {
    if presets_is_map && active_present && preset_is_map {
        1
    } else {
        0
    }
}

/// Mixture apply mask: bit0 enabled, bit1 silent policy.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_mixture_apply_mask(enabled_is_true: bool, policy_is_silent: bool) -> i64 {
    (if enabled_is_true { 1 } else { 0 }) + (if policy_is_silent { 2 } else { 0 })
}

/// Confirm result.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_confirm_result(agreed_is_true: bool, mounted: bool) -> bool {
    agreed_is_true && mounted
}

/// Amount preset item kept.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_amount_item_kept(is_string: bool, non_empty: bool) -> bool {
    is_string && non_empty
}

/// Key save/clear disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_key_disabled(busy: bool, selected_present: bool) -> bool {
    busy || !selected_present
}

/// Endpoint test result: transport auto, reachable.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_endpoint_test_mask(transport_empty: bool, reachable: bool) -> i64 {
    (if transport_empty { 1 } else { 0 }) + (if reachable { 2 } else { 0 })
}

/// Endpoint activate/delete disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_endpoint_disabled(busy: bool, id_empty: bool) -> bool {
    busy || id_empty
}

/// Account row: not disconnectable, disconnect enabled, disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_account_row_code(logged_in: bool, disconnectable: bool, busy: bool) -> i64 {
    if !(disconnectable && logged_in) {
        0
    } else if busy {
        2
    } else {
        1
    }
}

/// Preset apply refused.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_preset_apply_refused(preset_present: bool, preset_empty: bool) -> bool {
    !preset_present || preset_empty
}

/// Delegation banner shown.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_blocked_shown(blocked_present: bool, blocked_non_empty: bool) -> bool {
    blocked_present && blocked_non_empty
}

/// Backend save disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_backend_save_disabled(busy: bool, backend_present: bool) -> bool {
    busy || !backend_present
}

/// Backend row kept for save.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_backend_kept(available_is_true: bool, name_is_string: bool) -> bool {
    available_is_true && name_is_string
}

/// Dropdown value kept: value, null.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_dropdown_keep_code(in_list: bool) -> i64 {
    if in_list {
        0
    } else {
        1
    }
}

/// Profile checkbox: remove, keep existing, add new.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_profile_check_code(checked_is_true: bool, existing_found: bool) -> i64 {
    if !checked_is_true {
        0
    } else if existing_found {
        1
    } else {
        2
    }
}

/// Mixture save disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_mixture_save_disabled(busy: bool, mixture_present: bool) -> bool {
    busy || !mixture_present
}

/// USD label: empty, display, raw with dollar, raw bare; plus USD suffix
/// bit when the base lacks USD.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_usd_label_code(
    display_empty: bool,
    raw_empty: bool,
    raw_has_dollar: bool,
    base_contains_usd: bool,
) -> i64 {
    let base = if !display_empty {
        1
    } else if raw_empty {
        0
    } else if raw_has_dollar {
        2
    } else {
        3
    };
    if base == 0 || base_contains_usd {
        base
    } else {
        base + 4
    }
}

/// Plan confirm body variant from price/when emptiness.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_plan_confirm_code(price_empty: bool, when_empty: bool) -> i64 {
    match (price_empty, when_empty) {
        (true, true) => 0,
        (true, false) => 1,
        (false, true) => 2,
        (false, false) => 3,
    }
}

/// Charge gate: refuse, reuse key, new key.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_charge_gate_code(charge_unknown: bool, retry: bool, stored_non_empty: bool) -> i64 {
    if charge_unknown && !retry {
        0
    } else if retry && stored_non_empty {
        1
    } else {
        2
    }
}

/// Watched charge outcome: settled, unknown, other.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_watched_charge_code(is_settled: bool, is_unknown: bool) -> i64 {
    if is_settled {
        0
    } else if is_unknown {
        1
    } else {
        2
    }
}

/// Billing buy disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_buy_disabled(busy: bool, amount_present: bool, charge_unknown: bool) -> bool {
    busy || !amount_present || charge_unknown
}

/// Charge retry disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_retry_disabled(busy: bool, key_present: bool, amount_present: bool) -> bool {
    busy || !key_present || !amount_present
}

/// Auto-reload row shown.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_auto_reload_shown(
    reload_is_map: bool,
    threshold_is_string: bool,
    reload_to_is_string: bool,
) -> bool {
    reload_is_map && threshold_is_string && reload_to_is_string
}

/// Auto-reload editable.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_auto_reload_editable(billing_present: bool, editable: bool) -> bool {
    billing_present && editable
}

/// Plan tier row shown.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_tier_shown(
    plans_in_app: bool,
    is_enabled_true: bool,
    is_current_true: bool,
    tier_id_is_string: bool,
) -> bool {
    plans_in_app && is_enabled_true && !is_current_true && tier_id_is_string
}

/// Plan preview committable.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_plan_committable(ok_is_true: bool, can_commit: bool) -> bool {
    ok_is_true && can_commit
}

/// Plan confirm shown.
#[flutter_rust_bridge::frb(sync)]
pub fn ma_plan_confirm_shown(can_commit: bool, tier_present: bool) -> bool {
    can_commit && tier_present
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bools() {
        assert!(ma_slot_enabled_default(false, true));
        assert!(!ma_slot_enabled_default(true, true));
        assert!(ma_confirm_result(true, true));
        assert!(ma_amount_item_kept(true, true));
        assert!(ma_key_disabled(false, false));
        assert!(ma_endpoint_disabled(true, false));
        assert!(ma_preset_apply_refused(true, true));
        assert!(ma_blocked_shown(true, true));
        assert!(ma_backend_save_disabled(false, false));
        assert!(ma_backend_kept(true, true));
        assert!(ma_mixture_save_disabled(false, false));
        assert!(ma_buy_disabled(false, true, true));
        assert!(ma_retry_disabled(false, true, false));
        assert!(ma_auto_reload_shown(true, true, true));
        assert!(ma_auto_reload_editable(true, true));
        assert!(ma_tier_shown(true, true, false, true));
        assert!(!ma_tier_shown(true, true, true, true));
        assert!(ma_plan_committable(true, true));
        assert!(ma_plan_confirm_shown(true, true));
    }

    #[test]
    fn codes() {
        assert_eq!(ma_preset_row_mask(false, true, true), -1);
        assert_eq!(ma_preset_row_mask(true, true, false), 1);
        assert_eq!(ma_preset_include_mask(true, true), 3);
        assert_eq!(ma_keep_or_first_code(false, false), 1);
        assert_eq!(ma_keep_or_first_code(false, true), 2);
        assert_eq!(ma_mixture_source_code(true, true, true), 1);
        assert_eq!(ma_mixture_apply_mask(true, true), 3);
        assert_eq!(ma_endpoint_test_mask(true, true), 3);
        assert_eq!(ma_account_row_code(true, true, true), 2);
        assert_eq!(ma_account_row_code(false, true, false), 0);
        assert_eq!(ma_dropdown_keep_code(false), 1);
        assert_eq!(ma_profile_check_code(true, false), 2);
        assert_eq!(ma_usd_label_code(true, true, false, false), 0);
        assert_eq!(ma_usd_label_code(false, true, false, false), 5);
        assert_eq!(ma_usd_label_code(true, false, false, true), 3);
        assert_eq!(ma_plan_confirm_code(false, false), 3);
        assert_eq!(ma_charge_gate_code(true, false, true), 0);
        assert_eq!(ma_charge_gate_code(false, true, true), 1);
        assert_eq!(ma_watched_charge_code(false, true), 1);
    }
}
