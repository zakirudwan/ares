//! Fallback-model editor and generation-speed label decisions. Dart keeps
//! widgets, clients, objects and originals as fallback.

/// Widget update: 0 nothing, 1 reset and reload (client identity or
/// authority changed), 2 reload (refresh changed while not saving).
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_update_code(
    client_same: bool,
    authority_same: bool,
    refresh_same: bool,
    saving: bool,
) -> i32 {
    if !client_same || !authority_same {
        1
    } else if !refresh_same && !saving {
        2
    } else {
        0
    }
}

/// Editor gate: enabled, not loading, not saving, config present.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_editable_code(
    enabled: bool,
    loading: bool,
    saving: bool,
    has_config: bool,
) -> i32 {
    i32::from(enabled && !loading && !saving && has_config)
}

/// A captured generation is current only while mounted and unchanged.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_current_code(mounted: bool, generation: i32, current: i32) -> i32 {
    i32::from(mounted && generation == current)
}

/// Save action gate: editable, options settled, no incomplete row.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_save_code(
    editable: bool,
    options_loading: bool,
    any_incomplete: bool,
) -> i32 {
    i32::from(editable && !options_loading && !any_incomplete)
}

/// Save button gate: editable, options settled, every row complete
/// (vacuously true for no rows, as in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_save_button_code(
    editable: bool,
    options_loading: bool,
    all_complete: bool,
) -> i32 {
    i32::from(editable && !options_loading && all_complete)
}

/// Load-failure retry gate.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_retry_code(enabled: bool, saving: bool) -> i32 {
    i32::from(enabled && !saving)
}

/// Row plan [read_only, pick]: metadata or an unknown named provider is
/// read-only; picking needs an editable, settled, writable row.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_row_plan(
    has_metadata: bool,
    provider_nonempty: bool,
    provider_known: bool,
    editable: bool,
    options_loading: bool,
    options_failed: bool,
) -> Vec<i32> {
    let read_only = has_metadata || (provider_nonempty && !provider_known);
    let pick = editable && !options_loading && !options_failed && !read_only;
    vec![i32::from(read_only), i32::from(pick)]
}

/// Row buttons [up, down, delete] for an editable list.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_move_plan(editable: bool, index: i32, length: i32) -> Vec<i32> {
    vec![
        i32::from(editable && index > 0),
        i32::from(editable && index < length - 1),
        i32::from(editable),
    ]
}

/// Speed label plan [label_kind, description_kind]: 0 no rate, 1 current
/// sample wording, 2 last-response wording. The rate comes from the live
/// sample only while live is open, else from the latest sample; wording
/// follows whether a current sample exists at all, as in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn speed_label_plan(
    has_live: bool,
    live_closed: bool,
    has_current_sample: bool,
    current_rate_present: bool,
    latest_rate_present: bool,
) -> Vec<i32> {
    let active = has_live && !live_closed;
    let rate_present = if active {
        current_rate_present
    } else {
        latest_rate_present
    };
    if !rate_present {
        return vec![0, 0];
    }
    let kind = if has_current_sample { 1 } else { 2 };
    vec![kind, kind]
}

/// Breakdown footer: 0 no speed, 1 live sample present, 2 last response.
#[flutter_rust_bridge::frb(sync)]
pub fn speed_breakdown_code(has_speed: bool, has_live_sample: bool) -> i32 {
    if !has_speed {
        0
    } else if has_live_sample {
        1
    } else {
        2
    }
}

/// Scope notify gate: a non-identical speed object notifies.
#[flutter_rust_bridge::frb(sync)]
pub fn speed_notify_code(identical: bool) -> i32 {
    i32::from(!identical)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fallback_decisions() {
        assert_eq!(fallback_update_code(false, true, true, false), 1);
        assert_eq!(fallback_update_code(true, false, true, true), 1);
        assert_eq!(fallback_update_code(true, true, false, false), 2);
        assert_eq!(fallback_update_code(true, true, false, true), 0);
        assert_eq!(fallback_update_code(true, true, true, false), 0);
        assert_eq!(fallback_editable_code(true, false, false, true), 1);
        assert_eq!(fallback_editable_code(true, true, false, true), 0);
        assert_eq!(fallback_current_code(true, 3, 3), 1);
        assert_eq!(fallback_current_code(false, 3, 3), 0);
        assert_eq!(fallback_save_code(true, false, false), 1);
        assert_eq!(fallback_save_code(true, false, true), 0);
        assert_eq!(fallback_save_button_code(true, false, true), 1);
        assert_eq!(fallback_retry_code(true, false), 1);
        assert_eq!(fallback_retry_code(true, true), 0);
        assert_eq!(
            fallback_row_plan(false, true, false, true, false, false),
            vec![1, 0]
        );
        assert_eq!(
            fallback_row_plan(false, false, false, true, false, false),
            vec![0, 1]
        );
        assert_eq!(
            fallback_row_plan(true, false, false, true, false, false),
            vec![1, 0]
        );
        assert_eq!(fallback_move_plan(true, 0, 3), vec![0, 1, 1]);
        assert_eq!(fallback_move_plan(true, 2, 3), vec![1, 0, 1]);
        assert_eq!(fallback_move_plan(false, 1, 3), vec![0, 0, 0]);
    }

    #[test]
    fn speed_decisions() {
        assert_eq!(speed_label_plan(true, false, true, true, false), vec![1, 1]);
        assert_eq!(speed_label_plan(true, true, true, true, true), vec![1, 1]);
        assert_eq!(speed_label_plan(false, false, false, false, true), vec![2, 2]);
        assert_eq!(speed_label_plan(true, false, true, false, true), vec![0, 0]);
        assert_eq!(speed_label_plan(false, false, false, false, false), vec![0, 0]);
        assert_eq!(speed_breakdown_code(false, false), 0);
        assert_eq!(speed_breakdown_code(true, true), 1);
        assert_eq!(speed_breakdown_code(true, false), 2);
        assert_eq!(speed_notify_code(true), 0);
        assert_eq!(speed_notify_code(false), 1);
    }
}
