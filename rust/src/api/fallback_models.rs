//! Fallback-model editor leftover decisions. Flags/codes/counts only:
//! provider slugs, model ids, entry metadata and secrets stay in Dart,
//! which also keeps the originals as fallback. Negative/unknown codes
//! decline to the Dart original.

/// Load completion gate: 1 apply only while mounted and both the
/// generation and the request counter are still current, else 0 drop.
/// Negative counters decline (-1); Dart counters start at 0 and only
/// increment, so a negative means a caller bug, not a real case.
#[flutter_rust_bridge::frb(sync)]
pub fn fbm_request_code(
    mounted: bool,
    generation: i64,
    current_generation: i64,
    request: i64,
    current_request: i64,
) -> i64 {
    if generation < 0 || current_generation < 0 || request < 0 || current_request < 0 {
        return -1;
    }
    i64::from(mounted && generation == current_generation && request == current_request)
}

/// Discovery provider keep gate: 1 keep only a named, non-excluded
/// standard provider with a model list and no custom endpoint.
/// Dart computes every flag behind the original short-circuits
/// (slug shape, excluded equality, `== true`, URL blocking).
#[flutter_rust_bridge::frb(sync)]
pub fn fbm_provider_keep_code(
    slug_is_string: bool,
    slug_nonempty: bool,
    slug_excluded: bool,
    raw_is_list: bool,
    user_defined: bool,
    api_url_blocks: bool,
    base_url_blocks: bool,
) -> i64 {
    i64::from(
        slug_is_string
            && slug_nonempty
            && !slug_excluded
            && raw_is_list
            && !user_defined
            && !api_url_blocks
            && !base_url_blocks,
    )
}

/// Indices of model ids to keep, strictly increasing: present ids
/// whose Dart trim is non-empty and that are first occurrences
/// (Dart computes all three flags; ids themselves never cross).
/// Ragged input declines with [-1]; an empty plan is a valid result.
#[flutter_rust_bridge::frb(sync)]
pub fn fbm_model_ids_plan(
    present: Vec<bool>,
    trim_nonempty: Vec<bool>,
    first_occurrence: Vec<bool>,
) -> Vec<i64> {
    if present.len() != trim_nonempty.len() || present.len() != first_occurrence.len() {
        return vec![-1];
    }
    let mut kept = Vec::new();
    for (index, ((is_present, nonempty), first)) in present
        .iter()
        .zip(&trim_nonempty)
        .zip(&first_occurrence)
        .enumerate()
    {
        if *is_present && *nonempty && *first {
            kept.push(index as i64);
        }
    }
    kept
}

/// Save flow step. Phase 1 (after the set call): 0 drop stale,
/// 2 throw rejected, 1 continue to readback. Phase 2 (after the
/// readback): 0 drop, 3 throw mismatch, 4 apply success. Phase 3
/// (in catch): 0 drop, 5 apply failure. Phase 4 (closing): 0 stay
/// silent, 6 report saving finished. Other phases decline (-1).
/// Dart evaluates `confirms` only for phase 2; other phases pass a
/// dummy false so the secret-bearing deep-equal stays lazy.
#[flutter_rust_bridge::frb(sync)]
pub fn fbm_save_step_code(phase: i64, current: bool, accepted: bool, confirms: bool) -> i64 {
    match phase {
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
        3 => i64::from(current) * 5,
        4 => i64::from(current) * 6,
        _ => -1,
    }
}

/// Build layout plan, 10 slots of 0/1: [progress, load-failed
/// section, editor section, options progress, options-failed
/// section, empty text, incomplete text, save-failed text, saved
/// text, legacy section]. Slots 3..9 are gated by the editor
/// section (config present and not loading), exactly like the
/// nesting in Dart `build`.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn fbm_build_plan(
    loading: bool,
    saving: bool,
    load_failed: bool,
    has_config: bool,
    options_loading: bool,
    options_failed: bool,
    rows_empty: bool,
    any_incomplete: bool,
    save_failed: bool,
    saved: bool,
    legacy_nonempty: bool,
) -> Vec<i64> {
    let editor = has_config && !loading;
    vec![
        i64::from(loading || saving),
        i64::from(load_failed),
        i64::from(editor),
        i64::from(editor && options_loading),
        i64::from(editor && options_failed),
        i64::from(editor && rows_empty),
        i64::from(editor && any_incomplete),
        i64::from(editor && save_failed),
        i64::from(editor && saved),
        i64::from(editor && legacy_nonempty),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn request_code() {
        assert_eq!(fbm_request_code(true, 2, 2, 3, 3), 1);
        assert_eq!(fbm_request_code(false, 2, 2, 3, 3), 0);
        assert_eq!(fbm_request_code(true, 1, 2, 3, 3), 0);
        assert_eq!(fbm_request_code(true, 2, 2, 2, 3), 0);
        assert_eq!(fbm_request_code(true, -1, -1, 3, 3), -1);
        assert_eq!(fbm_request_code(true, 2, 2, -1, -1), -1);
        assert_eq!(fbm_request_code(true, 0, 0, 0, 0), 1);
    }

    #[test]
    fn provider_keep_exhaustive() {
        for bits in 0..128u32 {
            let f = |i: u32| bits & (1 << i) != 0;
            let expected = f(0) && f(1) && !f(2) && f(3) && !f(4) && !f(5) && !f(6);
            assert_eq!(
                fbm_provider_keep_code(f(0), f(1), f(2), f(3), f(4), f(5), f(6)),
                i64::from(expected),
                "bits {bits:07b}"
            );
        }
    }

    #[test]
    fn model_ids_plan() {
        // " a " kept, "" dropped, "a" kept, dup " a " dropped,
        // absent dropped; a sole "-1" id is an ordinary index now.
        assert_eq!(
            fbm_model_ids_plan(
                vec![true, true, true, true, false],
                vec![true, false, true, true, true],
                vec![true, true, true, false, true],
            ),
            vec![0, 2]
        );
        assert_eq!(
            fbm_model_ids_plan(vec![true], vec![true], vec![true]),
            vec![0]
        );
        assert_eq!(
            fbm_model_ids_plan(vec![false], vec![false], vec![false]),
            Vec::<i64>::new()
        );
        assert_eq!(
            fbm_model_ids_plan(vec![true], vec![], vec![true]),
            vec![-1]
        );
        assert_eq!(
            fbm_model_ids_plan(vec![], vec![], vec![]),
            Vec::<i64>::new()
        );
    }

    #[test]
    fn save_step() {
        for current in [false, true] {
            for accepted in [false, true] {
                for confirms in [false, true] {
                    assert_eq!(
                        fbm_save_step_code(1, current, accepted, confirms),
                        if !current {
                            0
                        } else if !accepted {
                            2
                        } else {
                            1
                        }
                    );
                    assert_eq!(
                        fbm_save_step_code(2, current, accepted, confirms),
                        if !current {
                            0
                        } else if !confirms {
                            3
                        } else {
                            4
                        }
                    );
                    assert_eq!(
                        fbm_save_step_code(3, current, accepted, confirms),
                        if current { 5 } else { 0 }
                    );
                    assert_eq!(
                        fbm_save_step_code(4, current, accepted, confirms),
                        if current { 6 } else { 0 }
                    );
                }
            }
        }
        assert_eq!(fbm_save_step_code(0, true, true, true), -1);
        assert_eq!(fbm_save_step_code(5, true, true, true), -1);
        assert_eq!(fbm_save_step_code(-1, true, true, true), -1);
    }

    #[test]
    fn build_plan_nesting() {
        // Editor on: every section follows its own flag.
        assert_eq!(
            fbm_build_plan(
                false, false, false, true, true, true, true, true, true, true, true
            ),
            vec![0, 0, 1, 1, 1, 1, 1, 1, 1, 1]
        );
        // Loading with a config: editor and everything nested is off,
        // even with options/legacy flags on; progress + load-failed on.
        assert_eq!(
            fbm_build_plan(
                true, false, true, true, true, true, true, true, true, true, true
            ),
            vec![1, 1, 0, 0, 0, 0, 0, 0, 0, 0]
        );
        // No config: editor off; saving alone still shows progress.
        assert_eq!(
            fbm_build_plan(
                false, true, false, false, true, true, true, true, true, true, true
            ),
            vec![1, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        );
        assert_eq!(
            fbm_build_plan(
                false, false, false, true, false, false, false, false, false, false, false
            ),
            vec![0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
        );
    }
}
