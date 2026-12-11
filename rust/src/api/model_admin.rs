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

// MA2 lifecycle plans: flag/count/code only across the bridge; ids, keys,
// amounts and text stay in Dart. -1 = decline (out-of-range code or
// count); the Dart wrapper latches native off and runs the verbatim HEAD
// fallback. Mounted is re-read in Dart after every await, exactly as HEAD.

/// Preset store read: stage 0 decode stored JSON, 1 read one row
/// (decline stage > 1). Bit0 use the decoded map / construct the preset.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_preset_store_read_plan(stage: i64, present_a: bool, present_b: bool) -> i32 {
    match stage {
        0 => i32::from(present_a && present_b),
        1 => i32::from(present_b),
        _ => -1,
    }
}

/// Preset store save: stage 0 per stored entry, 1 persist (decline
/// stage > 1). Bit0 include the entry, bit1 write prefs.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_preset_store_save_plan(stage: i64, entry_is_map: bool) -> i32 {
    match stage {
        0 => i32::from(entry_is_map),
        1 => 2,
        _ => -1,
    }
}

/// Init: stage 0 entry, 1 prefs arrived, 2 post-frame (decline > 2).
/// Bit0 fetch prefs / adopt the prefs store, bit1 schedule the load.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_init_plan(stage: i64, presets_present: bool, mounted: bool) -> i32 {
    match stage {
        0 => (if presets_present { 0 } else { 1 }) | 2,
        1 => i32::from(mounted && !presets_present),
        2 => i32::from(mounted) * 2,
        _ => -1,
    }
}

/// Dispose: bit0 close the owned client (no dashboard injected), bit1
/// dispose controllers, bit2 aggregator, bit3 reference rows, bit4
/// super. Decline a negative reference count.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_dispose_plan(dashboard_present: bool, reference_count: i64) -> i32 {
    if reference_count < 0 {
        -1
    } else {
        (if dashboard_present { 0 } else { 1 }) | 2 | 4 | 8 | 16
    }
}

/// Load one section: section 0 keys, 1 endpoints, 2 accounts, 3 presets,
/// 4 delegation, 5 mixture, 6 billing (decline section > 6). Bit0 apply
/// on mounted, bit1 throw (billing without rpc), bit2 presets no-op.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_load_section_plan(section: i64, mounted: bool, rpc_present: bool) -> i32 {
    match section {
        0 | 1 | 2 | 4 | 5 => i32::from(mounted),
        3 => 4,
        6 => {
            if rpc_present {
                i32::from(mounted)
            } else {
                2
            }
        }
        _ => -1,
    }
}

/// _run guard: stage 0 entry, 1 ModelAdminException, 2 other failure,
/// 3 finally (decline stage > 3). Bit0 enter, bit1 show localized error,
/// bit2 show generic error, bit3 clear busy.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_run_plan(stage: i64, busy: bool, mounted: bool) -> i32 {
    match stage {
        0 => i32::from(!busy),
        1 => i32::from(mounted) * 2,
        2 => i32::from(mounted) * 4,
        3 => i32::from(mounted) * 8,
        _ => -1,
    }
}

/// Section switch: bit0 handler enabled, bit1 apply section + load.
/// HEAD disables the dropdown while busy and ignores a null section.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_section_switch_plan(busy: bool, section_present: bool) -> i32 {
    if busy {
        0
    } else {
        1 | if section_present { 2 } else { 0 }
    }
}

/// Key save/clear: stage 0 confirm gate, 1 after mutation, 2 after key
/// refetch (decline stage > 2). Bit0 proceed, bit1 notice on mounted,
/// bit2 refetch keys (HEAD refetches even when unmounted), bit3 apply
/// keys on mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_key_mutation_plan(stage: i64, agreed: bool, mounted: bool) -> i32 {
    match stage {
        0 => i32::from(agreed),
        1 => (if mounted { 2 } else { 0 }) | 4,
        2 => i32::from(mounted) * 8,
        _ => -1,
    }
}

/// Endpoint select: bit0 set id + clear test result, bit1 fill fields +
/// clear key. Selecting '' (no endpoint) leaves the old fields stale,
/// exactly as HEAD.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_endpoint_select_plan(endpoint_present: bool) -> i32 {
    1 | if endpoint_present { 2 } else { 0 }
}

/// Endpoint mutations: action 0 test, 1 save, 2 activate, 3 delete;
/// stage 0 confirm gate, 1 after mutation, 2 after refetch (decline
/// action > 3 or stage > 2). Bit0 proceed, bit1 apply test result,
/// bit2 clear key (save, mounted or not), bit3 notice, bit4 refetch
/// endpoints (save/delete; HEAD activate does not refetch), bit5 reset
/// id + notice (delete), bit6 apply endpoints.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_endpoint_mutation_plan(action: i64, stage: i64, agreed: bool, mounted: bool) -> i32 {
    if !(0..=3).contains(&action) {
        return -1;
    }
    match stage {
        0 => match action {
            0 | 1 => 1,
            _ => i32::from(agreed),
        },
        1 => match action {
            0 => i32::from(mounted) * 2,
            1 => 4 | (if mounted { 8 } else { 0 }) | 16,
            2 => i32::from(mounted) * 8,
            _ => (if mounted { 32 } else { 0 }) | 16,
        },
        2 => i32::from(mounted) * 64,
        _ => -1,
    }
}

/// Account disconnect: stage 0 confirm gate, 1 after disconnect,
/// 2 after account refetch (decline stage > 2). Bit0 proceed, bit1
/// refetch accounts, bit2 apply accounts + notice on mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_account_disconnect_plan(stage: i64, agreed: bool, mounted: bool) -> i32 {
    match stage {
        0 => i32::from(agreed),
        1 => 2,
        2 => i32::from(mounted) * 4,
        _ => -1,
    }
}

/// Preset save/apply/clamp: action 0 save, 1 apply, 2 route clamp
/// (decline action > 2); stage 0 confirm gate, 1 after the await
/// (decline stage > 1). Bit0 proceed, bit1 notice/apply on mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_preset_mutation_plan(action: i64, stage: i64, agreed: bool, mounted: bool) -> i32 {
    if !(0..=2).contains(&action) {
        return -1;
    }
    match stage {
        0 => i32::from(agreed),
        1 => i32::from(mounted) * 2,
        _ => -1,
    }
}

/// Delegation saves: action 0 backend, 1 limits, 2 model routes,
/// 3 profile routes (decline action > 3). 1 show notice on mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_delegation_save_plan(action: i64, mounted: bool) -> i32 {
    match action {
        0..=3 => i32::from(mounted),
        _ => -1,
    }
}

/// Route edits: action 0 remove route, 1 add route, 2 profile checkbox
/// (decline action > 2). Bit0 apply the list edit, bit1 clear the
/// default route (it matched the removed route), bit2 include the
/// reasoning effort (non-empty), bit3 reuse the existing profile row.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_route_edit_plan(action: i64, flag_a: bool, flag_b: bool) -> i32 {
    match action {
        0 => 1 | if flag_a { 2 } else { 0 },
        1 => 1 | if flag_a { 4 } else { 0 },
        2 => {
            if flag_a {
                1 | if flag_b { 8 } else { 0 }
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Mixture apply: bit0 dispose old reference rows, bit1 apply setState,
/// bit2 aggregator came from a map, bit3 reference list came from a
/// list. Decline a negative old-reference count.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_mixture_apply_plan(
    aggregator_is_map: bool,
    references_is_list: bool,
    old_reference_count: i64,
) -> i32 {
    if old_reference_count < 0 {
        -1
    } else {
        (if old_reference_count > 0 { 1 } else { 0 })
            | 2
            | (if aggregator_is_map { 4 } else { 0 })
            | (if references_is_list { 8 } else { 0 })
    }
}

/// Mixture save: stage 0 entry inside the run guard (busy is already
/// true there by construction, so only the loaded mixture gates),
/// 1 after save (decline stage > 1). Bit0 proceed, bit1 notice.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_mixture_save_plan(stage: i64, busy: bool, mixture_present: bool, mounted: bool) -> i32 {
    let _ = busy;
    match stage {
        0 => i32::from(mixture_present),
        1 => i32::from(mounted) * 2,
        _ => -1,
    }
}

/// Buy credits: gate_code 0 refuse, 1 reuse stored key, 2 new key
/// (decline gate_code > 2); stage 0 gate, 1 buy result, 2 watch result,
/// 3 failure (decline stage > 3). Bit0 reuse key, bit1 new key, bit2
/// record key/amount on mounted, bit3 watch the charge, bit4 settle
/// setState, bit5 apply watched charge, bit6 clear unknown/key,
/// bit7 rethrow (unambiguous failure), bit8 mark charge unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_buy_credits_plan(
    stage: i64,
    gate_code: i64,
    mounted: bool,
    charge_present: bool,
    ambiguous: bool,
) -> i32 {
    if !(0..=2).contains(&gate_code) {
        return -1;
    }
    match stage {
        0 => match gate_code {
            0 => 0,
            1 => 1 | if mounted { 4 } else { 0 },
            _ => 2 | if mounted { 4 } else { 0 },
        },
        1 => {
            if !mounted {
                0
            } else if charge_present {
                8
            } else {
                16
            }
        }
        2 => i32::from(mounted) * 32,
        3 => {
            if ambiguous {
                i32::from(mounted) * 256
            } else {
                (if mounted { 64 } else { 0 }) | 128
            }
        }
        _ => -1,
    }
}

/// Watched charge outcome: code 0 settled, 1 unknown, 2 other (decline
/// code > 2). Bit0 clear unknown/key, bit1 settled notice, bit2 mark
/// unknown with key/amount, bit3 safe-message notice.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_watched_charge_plan(outcome_code: i64) -> i32 {
    match outcome_code {
        0 => 1 | 2,
        1 => 4,
        2 => 1 | 8,
        _ => -1,
    }
}

/// Billing toggles: action 0 auto-reload, 1 keep-going (decline > 1);
/// stage 0 confirm gate, 1 after the await (decline stage > 1). Bit0
/// proceed, bit1 updated notice, bit2 safe-message notice. HEAD does
/// not refetch billing after a toggle.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_billing_toggle_plan(
    action: i64,
    stage: i64,
    agreed: bool,
    mounted: bool,
    ok_true: bool,
) -> i32 {
    if !(0..=1).contains(&action) {
        return -1;
    }
    match stage {
        0 => i32::from(agreed),
        1 => {
            if mounted {
                if ok_true {
                    2
                } else {
                    4
                }
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Plan change: stage 0 preview entry, 1 preview result, 2 confirm
/// gate, 3 schedule result (decline stage > 3). Bit0 clear preview,
/// bit1 fill preview, bit2 reject preview with notice, bit3 proceed,
/// bit4 scheduled notice, bit5 safe-message notice.
#[flutter_rust_bridge::frb(sync)]
pub fn ma2_plan_change_plan(
    stage: i64,
    mounted: bool,
    agreed: bool,
    committable: bool,
    ok_true: bool,
) -> i32 {
    match stage {
        0 => i32::from(mounted),
        1 => {
            if !mounted {
                0
            } else if committable {
                2
            } else {
                4
            }
        }
        2 => i32::from(agreed) * 8,
        3 => {
            if mounted {
                if ok_true {
                    16
                } else {
                    32
                }
            } else {
                0
            }
        }
        _ => -1,
    }
}

#[cfg(test)]
mod ma2_tests {
    use super::*;

    #[test]
    fn ma2_truth_tables() {
        for stage in -1..=3i64 {
            for bits in 0..8u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want_read = match stage {
                    0 => i32::from(b(0) && b(1)),
                    1 => i32::from(b(1)),
                    _ => -1,
                };
                assert_eq!(ma2_preset_store_read_plan(stage, b(0), b(1)), want_read);
                let want_save = match stage {
                    0 => i32::from(b(0)),
                    1 => 2,
                    _ => -1,
                };
                assert_eq!(ma2_preset_store_save_plan(stage, b(0)), want_save);
                let want_init = match stage {
                    0 => (if b(0) { 0 } else { 1 }) | 2,
                    1 => i32::from(b(1) && !b(0)),
                    2 => i32::from(b(1)) * 2,
                    _ => -1,
                };
                assert_eq!(ma2_init_plan(stage, b(0), b(1)), want_init);
                let want_run = match stage {
                    0 => i32::from(!b(0)),
                    1 => i32::from(b(1)) * 2,
                    2 => i32::from(b(1)) * 4,
                    3 => i32::from(b(1)) * 8,
                    _ => -1,
                };
                assert_eq!(ma2_run_plan(stage, b(0), b(1)), want_run);
                let want_key = match stage {
                    0 => i32::from(b(0)),
                    1 => (if b(1) { 2 } else { 0 }) | 4,
                    2 => i32::from(b(1)) * 8,
                    _ => -1,
                };
                assert_eq!(ma2_key_mutation_plan(stage, b(0), b(1)), want_key);
                let want_acct = match stage {
                    0 => i32::from(b(0)),
                    1 => 2,
                    2 => i32::from(b(1)) * 4,
                    _ => -1,
                };
                assert_eq!(ma2_account_disconnect_plan(stage, b(0), b(1)), want_acct);
            }
        }
        assert_eq!(ma2_dispose_plan(true, 0), 30);
        assert_eq!(ma2_dispose_plan(false, 3), 31);
        assert_eq!(ma2_dispose_plan(false, -1), -1);
        // Section boundary: 6 (billing) valid, 7 declines.
        for section in -1..=8i64 {
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match section {
                    0 | 1 | 2 | 4 | 5 => i32::from(b(0)),
                    3 => 4,
                    6 => {
                        if b(1) {
                            i32::from(b(0))
                        } else {
                            2
                        }
                    }
                    _ => -1,
                };
                assert_eq!(ma2_load_section_plan(section, b(0), b(1)), want);
            }
        }
        for bits in 0..4u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            assert_eq!(
                ma2_section_switch_plan(b(0), b(1)),
                if b(0) { 0 } else { 1 | (i32::from(b(1)) * 2) }
            );
            assert_eq!(ma2_endpoint_select_plan(b(0)), 1 | (i32::from(b(0)) * 2));
        }
        for action in -1..=5i64 {
            for stage in -1..=3i64 {
                for bits in 0..4u32 {
                    let b = |i: u32| bits & (1 << i) != 0;
                    let want_ep = if !(0..=3).contains(&action) {
                        -1
                    } else {
                        match stage {
                            0 => match action {
                                0 | 1 => 1,
                                _ => i32::from(b(0)),
                            },
                            1 => match action {
                                0 => i32::from(b(1)) * 2,
                                1 => 4 | (if b(1) { 8 } else { 0 }) | 16,
                                2 => i32::from(b(1)) * 8,
                                _ => (if b(1) { 32 } else { 0 }) | 16,
                            },
                            2 => i32::from(b(1)) * 64,
                            _ => -1,
                        }
                    };
                    assert_eq!(
                        ma2_endpoint_mutation_plan(action, stage, b(0), b(1)),
                        want_ep
                    );
                    let want_preset = if !(0..=2).contains(&action) {
                        -1
                    } else {
                        match stage {
                            0 => i32::from(b(0)),
                            1 => i32::from(b(1)) * 2,
                            _ => -1,
                        }
                    };
                    assert_eq!(
                        ma2_preset_mutation_plan(action, stage, b(0), b(1)),
                        want_preset
                    );
                    let want_bill = if !(0..=1).contains(&action) {
                        -1
                    } else {
                        match stage {
                            0 => i32::from(b(0)),
                            1 => {
                                if b(1) {
                                    2
                                } else {
                                    0
                                }
                            }
                            _ => -1,
                        }
                    };
                    assert_eq!(
                        ma2_billing_toggle_plan(action, stage, b(0), b(1), true),
                        want_bill
                    );
                }
            }
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                assert_eq!(
                    ma2_delegation_save_plan(action, b(0)),
                    if (0..=3).contains(&action) {
                        i32::from(b(0))
                    } else {
                        -1
                    }
                );
                let want_route = match action {
                    0 => 1 | (i32::from(b(0)) * 2),
                    1 => 1 | (i32::from(b(0)) * 4),
                    2 => {
                        if b(0) {
                            1 | (i32::from(b(1)) * 8)
                        } else {
                            0
                        }
                    }
                    _ => -1,
                };
                assert_eq!(ma2_route_edit_plan(action, b(0), b(1)), want_route);
            }
        }
        assert_eq!(ma2_mixture_apply_plan(true, true, 2), 15);
        assert_eq!(ma2_mixture_apply_plan(false, false, 0), 2);
        assert_eq!(ma2_mixture_apply_plan(true, true, -1), -1);
        for stage in -1..=2i64 {
            for bits in 0..8u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match stage {
                    0 => i32::from(b(1)),
                    1 => i32::from(b(2)) * 2,
                    _ => -1,
                };
                assert_eq!(ma2_mixture_save_plan(stage, b(0), b(1), b(2)), want);
            }
        }
        // Buy gate boundary: gate 2 valid, 3 declines at every stage.
        for stage in -1..=4i64 {
            for gate in -1..=3i64 {
                for bits in 0..8u32 {
                    let b = |i: u32| bits & (1 << i) != 0;
                    let want = if !(0..=2).contains(&gate) {
                        -1
                    } else {
                        match stage {
                            0 => match gate {
                                0 => 0,
                                1 => 1 | (i32::from(b(0)) * 4),
                                _ => 2 | (i32::from(b(0)) * 4),
                            },
                            1 => {
                                if !b(0) {
                                    0
                                } else if b(1) {
                                    8
                                } else {
                                    16
                                }
                            }
                            2 => i32::from(b(0)) * 32,
                            3 => {
                                if b(2) {
                                    i32::from(b(0)) * 256
                                } else {
                                    (i32::from(b(0)) * 64) | 128
                                }
                            }
                            _ => -1,
                        }
                    };
                    assert_eq!(ma2_buy_credits_plan(stage, gate, b(0), b(1), b(2)), want);
                }
            }
        }
        assert_eq!(ma2_watched_charge_plan(0), 3);
        assert_eq!(ma2_watched_charge_plan(1), 4);
        assert_eq!(ma2_watched_charge_plan(2), 9);
        assert_eq!(ma2_watched_charge_plan(3), -1);
        assert_eq!(ma2_watched_charge_plan(-1), -1);
        for stage in -1..=4i64 {
            for bits in 0..16u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match stage {
                    0 => i32::from(b(0)),
                    1 => {
                        if !b(0) {
                            0
                        } else if b(2) {
                            2
                        } else {
                            4
                        }
                    }
                    2 => i32::from(b(1)) * 8,
                    3 => {
                        if b(0) {
                            if b(3) {
                                16
                            } else {
                                32
                            }
                        } else {
                            0
                        }
                    }
                    _ => -1,
                };
                assert_eq!(ma2_plan_change_plan(stage, b(0), b(1), b(2), b(3)), want);
            }
        }
    }
}
