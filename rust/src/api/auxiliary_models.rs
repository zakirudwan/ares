//! Consolidated decisions from `core/widgets/auxiliary_models.dart`.
//! Only flags/codes/counts/indices cross; slug/model/label/URL/l10n stay Dart.
//! Identity/trivial decisions from the old 25-function module live in Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn axm_update_code(client_not_identical: bool, authority_neq: bool, refresh_neq: bool) -> i64 {
    if client_not_identical || authority_neq {
        2
    } else if refresh_neq {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn axm_request_code(mounted: bool, generation: i64, current_generation: i64) -> i64 {
    if generation < 0 || current_generation < 0 {
        -1
    } else if mounted && generation == current_generation {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn axm_provider_keep_code(
    slug_is_string: bool,
    slug_excluded: bool,
    raw_is_list: bool,
    user_defined_true: bool,
    api_url_blocks: bool,
    base_url_blocks: bool,
) -> i64 {
    if slug_is_string
        && !slug_excluded
        && raw_is_list
        && !user_defined_true
        && !api_url_blocks
        && !base_url_blocks
    {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn axm_model_ids_plan(
    present: Vec<bool>,
    nonempty: Vec<bool>,
    first_occurrence: Vec<bool>,
) -> Vec<i64> {
    if present.len() != nonempty.len() || present.len() != first_occurrence.len() {
        return vec![-1];
    }
    let mut plan = Vec::new();
    for i in 0..present.len() {
        if present[i] && nonempty[i] && first_occurrence[i] {
            plan.push(i as i64);
        }
    }
    plan
}

#[flutter_rust_bridge::frb(sync)]
pub fn axm_apply_step_code(
    phase: i64,
    busy: bool,
    enabled: bool,
    current: bool,
    accepted: bool,
    confirms: bool,
) -> i64 {
    match phase {
        0 => {
            if busy || !enabled {
                0
            } else {
                1
            }
        }
        1 => {
            if !current {
                0
            } else if !accepted {
                2
            } else {
                1
            }
        }
        2 => {
            if !current {
                0
            } else if !confirms {
                3
            } else {
                4
            }
        }
        3 => {
            if !current {
                0
            } else {
                5
            }
        }
        _ => -1,
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn axm_build_plan(busy: bool, failed: bool, enabled: bool) -> Vec<i64> {
    vec![
        i64::from(busy),
        i64::from(failed),
        i64::from(!busy && enabled),
        i64::from(busy || !enabled),
    ]
}

#[flutter_rust_bridge::frb(sync)]
pub fn axm_task_plan(
    base_url_nonempty: bool,
    provider_custom: bool,
    provider_local: bool,
    provider_auto: bool,
    model_empty: bool,
    busy: bool,
) -> Vec<i64> {
    let custom = base_url_nonempty || provider_custom || provider_local;
    vec![
        i64::from(custom),
        i64::from(!custom && !provider_auto),
        i64::from(!custom && (busy || (!provider_auto && model_empty))),
        i64::from(!custom && busy),
        i64::from(!custom && !model_empty),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn auxiliary_models_consolidated_decisions() {
        // update: reset wins over refresh
        assert_eq!(axm_update_code(true, false, true), 2);
        assert_eq!(axm_update_code(false, true, true), 2);
        assert_eq!(axm_update_code(false, false, true), 1);
        assert_eq!(axm_update_code(false, false, false), 0);
        // request: current/stale/decline
        assert_eq!(axm_request_code(true, 3, 3), 1);
        assert_eq!(axm_request_code(false, 3, 3), 0);
        assert_eq!(axm_request_code(true, 2, 3), 0);
        assert_eq!(axm_request_code(true, -1, 3), -1);
        assert_eq!(axm_request_code(true, 3, -1), -1);
        // provider keep: exhaustive 64, only all-clear keeps; note no
        // slug-nonempty condition exists in the original.
        for mask in 0..64u32 {
            let f = |bit: u32| mask & (1 << bit) != 0;
            let keep = axm_provider_keep_code(f(0), f(1), f(2), f(3), f(4), f(5));
            let expected = i64::from(f(0) && !f(1) && f(2) && !f(3) && !f(4) && !f(5));
            assert_eq!(keep, expected, "mask {mask}");
        }
        // ids plan: first-occurrence among present+nonempty, no trim
        assert_eq!(
            axm_model_ids_plan(
                vec![true, true, true, false, true, true],
                vec![true, true, true, false, false, true],
                vec![true, false, true, false, false, true],
            ),
            vec![0, 2, 5]
        );
        assert_eq!(axm_model_ids_plan(vec![], vec![], vec![]), Vec::<i64>::new());
        assert_eq!(
            axm_model_ids_plan(vec![true], vec![], vec![true]),
            vec![-1]
        );
        // apply steps
        assert_eq!(axm_apply_step_code(0, true, true, false, false, false), 0);
        assert_eq!(axm_apply_step_code(0, false, false, false, false, false), 0);
        assert_eq!(axm_apply_step_code(0, false, true, false, false, false), 1);
        assert_eq!(axm_apply_step_code(1, false, true, false, true, false), 0);
        assert_eq!(axm_apply_step_code(1, false, true, true, false, false), 2);
        assert_eq!(axm_apply_step_code(1, false, true, true, true, false), 1);
        assert_eq!(axm_apply_step_code(2, false, true, false, true, true), 0);
        assert_eq!(axm_apply_step_code(2, false, true, true, true, false), 3);
        assert_eq!(axm_apply_step_code(2, false, true, true, true, true), 4);
        assert_eq!(axm_apply_step_code(3, false, true, false, false, false), 0);
        assert_eq!(axm_apply_step_code(3, false, true, true, false, false), 5);
        assert_eq!(axm_apply_step_code(4, false, true, true, true, true), -1);
        assert_eq!(axm_apply_step_code(-1, false, true, true, true, true), -1);
        // build plan slots [progress, failed, retry-enabled, task-busy]
        assert_eq!(axm_build_plan(true, false, true), vec![1, 0, 0, 1]);
        assert_eq!(axm_build_plan(false, true, true), vec![0, 1, 1, 0]);
        assert_eq!(axm_build_plan(false, true, false), vec![0, 1, 0, 1]);
        assert_eq!(axm_build_plan(false, false, true), vec![0, 0, 1, 0]);
        // task plan slots [custom, show-model, save-disabled, dropdown-disabled, include]
        assert_eq!(
            axm_task_plan(false, false, false, true, true, false),
            vec![0, 0, 0, 0, 0]
        );
        assert_eq!(
            axm_task_plan(false, false, false, false, true, false),
            vec![0, 1, 1, 0, 0]
        );
        assert_eq!(
            axm_task_plan(false, false, false, false, false, true),
            vec![0, 1, 1, 1, 1]
        );
        // custom gates every later slot
        assert_eq!(
            axm_task_plan(true, false, false, false, false, false),
            vec![1, 0, 0, 0, 0]
        );
        assert_eq!(
            axm_task_plan(false, true, false, false, false, true),
            vec![1, 0, 0, 0, 0]
        );
        assert_eq!(
            axm_task_plan(false, false, true, true, false, false),
            vec![1, 0, 0, 0, 0]
        );
    }
}
