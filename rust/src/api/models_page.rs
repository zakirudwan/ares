//! Pure decisions from `models_page.dart`. Only flags, codes and counts
//! cross the bridge; ids, names, labels and content stay in Dart.
//! Rerun note: the branch APK build failed on infra while main passed.

/// A readable key falls back to the raw key when nothing readable remains.
#[flutter_rust_bridge::frb(sync)]
pub fn md_readable_fallback(words_empty: bool) -> bool {
    words_empty
}

/// An unknown effort wire value is shown as-is.
#[flutter_rust_bridge::frb(sync)]
pub fn md_effort_fallback(found: bool) -> bool {
    !found
}

/// The controller is recreated when the client or the connection changes.
#[flutter_rust_bridge::frb(sync)]
pub fn md_recreate_controller(client_changed: bool, connection_changed: bool) -> bool {
    client_changed || connection_changed
}

/// A commit result is dropped when unmounted or the controller changed.
#[flutter_rust_bridge::frb(sync)]
pub fn md_commit_abort(mounted: bool, same_controller: bool) -> bool {
    !mounted || !same_controller
}

/// A confirmed change proceeds only on agreement, mounted, same controller.
#[flutter_rust_bridge::frb(sync)]
pub fn md_confirm_abort(agreed: bool, mounted: bool, same_controller: bool) -> bool {
    !agreed || !mounted || !same_controller
}

/// Save outcome: 0 saved, 1 unavailable or failed.
#[flutter_rust_bridge::frb(sync)]
pub fn md_saved_code(is_saved: bool) -> i64 {
    if is_saved { 0 } else { 1 }
}

/// Changing the main model needs a catalog, a main model and permission.
#[flutter_rust_bridge::frb(sync)]
pub fn md_change_main_refused(catalog_null: bool, main_null: bool, can_change: bool) -> bool {
    catalog_null || main_null || !can_change
}

/// A pick is dropped when it is not a model pick, unmounted or stale.
#[flutter_rust_bridge::frb(sync)]
pub fn md_pick_abort(is_pick: bool, mounted: bool, same_controller: bool) -> bool {
    !is_pick || !mounted || !same_controller
}

/// Picking the route already in use is a no-op.
#[flutter_rust_bridge::frb(sync)]
pub fn md_same_route(provider_same: bool, model_same: bool) -> bool {
    provider_same && model_same
}

/// Changing a helper task needs a catalog, a non-endpoint task, permission.
#[flutter_rust_bridge::frb(sync)]
pub fn md_change_aux_refused(catalog_null: bool, endpoint: bool, can_edit: bool) -> bool {
    catalog_null || endpoint || !can_edit
}

/// Selected route shown in the sheet: 0 none (uses default), 1 the task's own.
#[flutter_rust_bridge::frb(sync)]
pub fn md_aux_selected_code(uses_default: bool) -> i64 {
    if uses_default { 0 } else { 1 }
}

/// A null pick, unmount or stale controller drops the helper change.
#[flutter_rust_bridge::frb(sync)]
pub fn md_pick_null_abort(pick_null: bool, mounted: bool, same_controller: bool) -> bool {
    pick_null || !mounted || !same_controller
}

/// Adding a fallback needs a catalog and permission.
#[flutter_rust_bridge::frb(sync)]
pub fn md_add_fallback_refused(catalog_null: bool, can_edit: bool) -> bool {
    catalog_null || !can_edit
}

/// A fallback is added only from a model pick on the same controller.
#[flutter_rust_bridge::frb(sync)]
pub fn md_add_fallback_proceed(is_pick: bool, same_controller: bool) -> bool {
    is_pick && same_controller
}

/// Changing a fallback row needs catalog, permission and a live index.
#[flutter_rust_bridge::frb(sync)]
pub fn md_change_fallback_refused(
    catalog_null: bool,
    can_edit: bool,
    index: i64,
    length: i64,
) -> bool {
    catalog_null || !can_edit || index >= length
}

/// Only the tapped row is replaced, and only while it is still that row.
#[flutter_rust_bridge::frb(sync)]
pub fn md_replace_fallback_proceed(
    is_pick: bool,
    same_controller: bool,
    index: i64,
    length: i64,
    same_entry: bool,
) -> bool {
    is_pick && same_controller && index < length && same_entry
}

/// Browsing a provider needs the catalog.
#[flutter_rust_bridge::frb(sync)]
pub fn md_browse_refused(catalog_null: bool) -> bool {
    catalog_null
}

/// The top progress bar shows while saving or loading.
#[flutter_rust_bridge::frb(sync)]
pub fn md_progress_visible(saving: bool, loading: bool) -> bool {
    saving || loading
}

/// Section state: 0 unavailable, 1 loading, 2 content.
#[flutter_rust_bridge::frb(sync)]
pub fn md_section_code(failed: bool, data_null: bool, loading: bool) -> i64 {
    if failed || (data_null && !loading) {
        0
    } else if data_null {
        1
    } else {
        2
    }
}

/// Retry is offered only while not saving.
#[flutter_rust_bridge::frb(sync)]
pub fn md_retry_enabled(saving: bool) -> bool {
    !saving
}

/// Ability pills: bit0 tools, bit1 vision, bit2 reasoning, bit3 fast,
/// bit4 rate limited. Only a literal true shows a pill.
#[flutter_rust_bridge::frb(sync)]
pub fn md_pill_mask(
    tools: bool,
    vision: bool,
    reasoning: bool,
    fast: bool,
    limited: bool,
) -> i64 {
    (tools as i64)
        | (vision as i64) << 1
        | (reasoning as i64) << 2
        | (fast as i64) << 3
        | (limited as i64) << 4
}

/// The context window is overridden when both are set and they differ.
#[flutter_rust_bridge::frb(sync)]
pub fn md_context_overridden(config_context: i64, auto_context: i64) -> bool {
    config_context > 0 && auto_context > 0 && auto_context != config_context
}

/// Price facts: 0 no price, 1 free, 2 priced rows.
#[flutter_rust_bridge::frb(sync)]
pub fn md_price_code(price_present: bool, free: bool) -> i64 {
    if !price_present {
        0
    } else if free {
        1
    } else {
        2
    }
}

/// Priced rows shown: bit0 input, bit1 output, bit2 cache.
#[flutter_rust_bridge::frb(sync)]
pub fn md_price_facts_mask(input_shown: bool, output_shown: bool, cache_present: bool) -> i64 {
    (input_shown as i64) | (output_shown as i64) << 1 | (cache_present as i64) << 2
}

/// The change button shows while a change is possible in principle.
#[flutter_rust_bridge::frb(sync)]
pub fn md_changeable(endpoint_only: bool, catalog_present: bool) -> bool {
    !endpoint_only && catalog_present
}

/// Card note: 0 none, 1 route unverified, 2 custom endpoint,
/// 3 catalog unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn md_note_code(
    route_verified: bool,
    endpoint_only: bool,
    catalog_null: bool,
    catalog_failed: bool,
) -> i64 {
    if !route_verified {
        1
    } else if endpoint_only {
        2
    } else if catalog_null && catalog_failed {
        3
    } else {
        0
    }
}

/// Fallback row actions: bit0 change, bit1 up, bit2 down, bit3 remove.
#[flutter_rust_bridge::frb(sync)]
pub fn md_fallback_row_mask(
    edit: bool,
    catalog_present: bool,
    locked: bool,
    index: i64,
    length: i64,
) -> i64 {
    let change = edit && catalog_present && !locked;
    let up = edit && index > 0;
    let down = edit && index < length - 1;
    (change as i64) | (up as i64) << 1 | (down as i64) << 2 | (edit as i64) << 3
}

/// The catalog note shows when the catalog failed to load.
#[flutter_rust_bridge::frb(sync)]
pub fn md_catalog_note(catalog_null: bool, catalog_failed: bool) -> bool {
    catalog_null && catalog_failed
}

/// A helper task is editable when it is not an endpoint and catalog exists.
#[flutter_rust_bridge::frb(sync)]
pub fn md_aux_editable(endpoint: bool, catalog_present: bool) -> bool {
    !endpoint && catalog_present
}

/// Helper value source: 0 custom endpoint, 1 uses default with no effective
/// model, 2 the effective or own route.
#[flutter_rust_bridge::frb(sync)]
pub fn md_aux_value_code(endpoint: bool, uses_default: bool, effective_null: bool) -> i64 {
    if endpoint {
        0
    } else if uses_default && effective_null {
        1
    } else {
        2
    }
}

/// Helper pill: 0 uses-default, 1 the model, 2 none.
#[flutter_rust_bridge::frb(sync)]
pub fn md_aux_pill_code(model_empty: bool, endpoint: bool) -> i64 {
    if model_empty && !endpoint {
        0
    } else if !model_empty {
        1
    } else {
        2
    }
}

/// Helper pill tone: 0 neutral for endpoints, 1 accent otherwise.
#[flutter_rust_bridge::frb(sync)]
pub fn md_aux_tone_code(endpoint: bool) -> i64 {
    if endpoint { 0 } else { 1 }
}

/// A helper row taps through only when editable and permitted.
#[flutter_rust_bridge::frb(sync)]
pub fn md_aux_tap_enabled(editable: bool, can_edit: bool) -> bool {
    editable && can_edit
}

/// Provider section: 0 unavailable, 1 loading, 2 none set up, 3 list.
#[flutter_rust_bridge::frb(sync)]
pub fn md_provider_section_code(
    catalog_null: bool,
    catalog_loading: bool,
    providers_empty: bool,
) -> i64 {
    if catalog_null && !catalog_loading {
        0
    } else if catalog_null {
        1
    } else if providers_empty {
        2
    } else {
        3
    }
}

/// A provider row browses only when it has models.
#[flutter_rust_bridge::frb(sync)]
pub fn md_provider_tap_enabled(models_empty: bool) -> bool {
    !models_empty
}

/// The OAuth flow store exists only with preferences.
#[flutter_rust_bridge::frb(sync)]
pub fn md_flow_store_present(preferences_null: bool) -> bool {
    !preferences_null
}

/// A hairline separates every row after the first.
#[flutter_rust_bridge::frb(sync)]
pub fn md_separator(index: i64) -> bool {
    index > 0
}

/// A detail line shows only when present and non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn md_detail_shown(detail_present: bool, detail_nonempty: bool) -> bool {
    detail_present && detail_nonempty
}

/// Provider pills: bit0 in use, bit1 rate limited.
#[flutter_rust_bridge::frb(sync)]
pub fn md_provider_pills_mask(in_use: bool, limited: bool) -> i64 {
    (in_use as i64) | (limited as i64) << 1
}

/// The quota reset line shows for a limited provider with a reset time.
#[flutter_rust_bridge::frb(sync)]
pub fn md_limited_reset_shown(limited: bool, until_present: bool) -> bool {
    limited && until_present
}

/// The account reset line shows for a limited account with a reset time.
#[flutter_rust_bridge::frb(sync)]
pub fn md_account_reset_shown(state_limited: bool, resets_present: bool) -> bool {
    state_limited && resets_present
}

/// An unnamed account falls back to its numbered label.
#[flutter_rust_bridge::frb(sync)]
pub fn md_account_label_fallback(label_empty: bool) -> bool {
    label_empty
}

/// Usage turns warning at ninety percent.
#[flutter_rust_bridge::frb(sync)]
pub fn md_usage_warning(used_rounded: i64) -> bool {
    used_rounded >= 90
}

/// Remaining allowance percent.
#[flutter_rust_bridge::frb(sync)]
pub fn md_usage_remaining(used_rounded: i64) -> i64 {
    100 - used_rounded
}

/// Usage bar fraction.
#[flutter_rust_bridge::frb(sync)]
pub fn md_usage_fraction(used_percent: f64) -> f64 {
    used_percent / 100.0
}

/// The add-fallback row taps through only when editing with a catalog.
#[flutter_rust_bridge::frb(sync)]
pub fn md_fallback_add_enabled(edit: bool, catalog_present: bool) -> bool {
    edit && catalog_present
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates_and_sections() {
        assert!(md_recreate_controller(true, false));
        assert!(!md_recreate_controller(false, false));
        assert!(md_commit_abort(false, true));
        assert!(!md_commit_abort(true, true));
        assert!(md_confirm_abort(false, true, true));
        assert_eq!(md_saved_code(true), 0);
        assert_eq!(md_saved_code(false), 1);
        assert!(md_change_main_refused(false, false, false));
        assert!(!md_change_main_refused(false, false, true));
        assert!(md_same_route(true, true));
        assert_eq!(md_section_code(true, false, false), 0);
        assert_eq!(md_section_code(false, true, false), 0);
        assert_eq!(md_section_code(false, true, true), 1);
        assert_eq!(md_section_code(false, false, false), 2);
        assert_eq!(md_provider_section_code(true, false, false), 0);
        assert_eq!(md_provider_section_code(true, true, false), 1);
        assert_eq!(md_provider_section_code(false, false, true), 2);
        assert_eq!(md_provider_section_code(false, false, false), 3);
        assert_eq!(md_note_code(false, true, true, true), 1);
        assert_eq!(md_note_code(true, true, true, true), 2);
        assert_eq!(md_note_code(true, false, true, true), 3);
        assert_eq!(md_note_code(true, false, false, true), 0);
    }

    #[test]
    fn masks_and_usage() {
        assert_eq!(md_pill_mask(true, false, true, false, true), 0b10101);
        assert_eq!(md_price_code(false, true), 0);
        assert_eq!(md_price_code(true, true), 1);
        assert_eq!(md_price_code(true, false), 2);
        assert_eq!(md_price_facts_mask(true, false, true), 0b101);
        assert_eq!(md_fallback_row_mask(true, true, false, 0, 3), 0b1101);
        assert_eq!(md_fallback_row_mask(true, true, true, 2, 3), 0b1010);
        assert_eq!(md_fallback_row_mask(false, true, false, 1, 3), 0);
        assert!(md_context_overridden(100, 200));
        assert!(!md_context_overridden(100, 100));
        assert!(!md_context_overridden(0, 200));
        assert_eq!(md_aux_value_code(true, true, true), 0);
        assert_eq!(md_aux_value_code(false, true, true), 1);
        assert_eq!(md_aux_value_code(false, true, false), 2);
        assert_eq!(md_aux_pill_code(true, false), 0);
        assert_eq!(md_aux_pill_code(false, true), 1);
        assert_eq!(md_aux_pill_code(true, true), 2);
        assert!(md_usage_warning(90));
        assert!(!md_usage_warning(89));
        assert_eq!(md_usage_remaining(30), 70);
        assert_eq!(md_usage_fraction(25.0), 0.25);
        assert!(md_replace_fallback_proceed(true, true, 1, 3, true));
        assert!(!md_replace_fallback_proceed(true, true, 3, 3, true));
    }
}
