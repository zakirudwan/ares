//! Model-catalog and connection-check decisions. Flag/code/count
//! only: text, ids, hostnames and l10n stay in Dart, which also
//! computes trim/equality/prefix checks and keeps the originals
//! as fallback.

const LIMIT: f64 = 9_007_199_254_740_992.0;

/// Price known: 1 when free or either side non-empty, else 0.
/// Dart trims and maps "?" to empty before sending the flags.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_price_code(free: bool, input_empty: bool, output_empty: bool) -> i32 {
    i32::from(free || !input_empty || !output_empty)
}

/// Usage percent clamped 0..100; NaN declines (Dart fallback).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_usage_percent(value: f64) -> f64 {
    if value.is_nan() {
        return f64::NAN;
    }
    value.clamp(0.0, 100.0)
}

/// Provider slug source: 1 slug, 2 id fallback, 0 skip
/// (chosen value empty or "auto"; a present empty slug does
/// not fall back to id).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_slug_code(
    has_slug: bool,
    slug_empty: bool,
    slug_auto: bool,
    has_id: bool,
    id_empty: bool,
    id_auto: bool,
) -> i32 {
    if has_slug {
        if slug_empty || slug_auto { 0 } else { 1 }
    } else if has_id {
        if id_empty || id_auto { 0 } else { 2 }
    } else {
        0
    }
}

/// Model id source: 1 string entry, 2 map id, 0 skip empty.
/// A present empty string does not fall back to the map id.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_model_id_code(
    has_string: bool,
    string_empty: bool,
    has_map_id: bool,
    map_id_empty: bool,
) -> i32 {
    if has_string {
        if string_empty { 0 } else { 1 }
    } else if has_map_id {
        if map_id_empty { 0 } else { 2 }
    } else {
        0
    }
}

/// Gateway-only: unnamed endpoint or custom: prefix (Dart
/// computes trim/lowercase/prefix on the slug).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_gateway_only_code(unnamed: bool, custom_prefix: bool) -> i32 {
    i32::from(unnamed || custom_prefix)
}

/// Total models; -1 declines an inexact total.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_total_models(has_total: bool, total: f64, models_len: i32) -> f64 {
    if has_total && (!total.is_finite() || total.abs() > LIMIT || total.fract() != 0.0) {
        return -1.0;
    }
    if has_total && total > f64::from(models_len) {
        total
    } else {
        f64::from(models_len)
    }
}

/// Trimmed text present: 1 keep Dart's trimmed text, 0 empty/absent.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_trimmed_code(has_value: bool, trimmed_empty: bool) -> i32 {
    i32::from(has_value && !trimmed_empty)
}

/// Provider display name source: 1 trimmed name, 0 slug.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_name_code(has_name: bool, trimmed_empty: bool) -> i32 {
    i32::from(has_name && !trimmed_empty)
}

/// Assignable provider: not gateway-only and has models.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_assignable_code(gateway_only: bool, models_len: i32) -> i32 {
    i32::from(!gateway_only && models_len > 0)
}

/// Can assign: row exists, not gateway-only, entry exists, not locked.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_can_assign_code(
    row_exists: bool,
    gateway_only: bool,
    entry_exists: bool,
    locked: bool,
) -> i32 {
    i32::from(row_exists && !gateway_only && entry_exists && !locked)
}

/// Positive count or 0; -1 declines an inexact value.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_count_plan(has_int: bool, value: f64) -> f64 {
    if !has_int {
        return 0.0;
    }
    if !value.is_finite() || value.abs() > LIMIT || value.fract() != 0.0 {
        return -1.0;
    }
    if value > 0.0 { value } else { 0.0 }
}

/// Assigned main model: provider and model both non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_assigned_code(provider_empty: bool, model_empty: bool) -> i32 {
    i32::from(!provider_empty && !model_empty)
}

/// Aux provider source: 1 the provider value, 0 auto
/// (absent or empty; whitespace-only is kept as-is).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aux_provider_code(has_provider: bool, provider_empty: bool) -> i32 {
    i32::from(has_provider && !provider_empty)
}

/// Aux endpoint: own base URL or unnamed-endpoint provider.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aux_endpoint_code(has_base_url: bool, unnamed: bool) -> i32 {
    i32::from(has_base_url || unnamed)
}

/// Aux uses default: provider auto and no model.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aux_default_code(provider_auto: bool, model_empty: bool) -> i32 {
    i32::from(provider_auto && model_empty)
}

/// Token count plan [code, scaled, digits]: 0 plain, 1 thousands,
/// 2 millions, [-1] decline. Dart formats with toStringAsFixed
/// and trims trailing zeros; near a half-step the two roundings
/// can differ, so decline there.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_token_count_plan(n: f64) -> Vec<f64> {
    if !n.is_finite() || n.abs() > LIMIT || n.fract() != 0.0 {
        return vec![-1.0];
    }
    let (code, scaled, digits) = if n >= 1_000_000.0 {
        (2.0, n / 1_000_000.0, 2.0)
    } else if n >= 1000.0 {
        (1.0, n / 1000.0, 1.0)
    } else {
        return vec![0.0, n, 0.0];
    };
    let step = scaled * 10f64.powf(digits);
    if (step.fract() - 0.5).abs() < 1e-9 {
        return vec![-1.0];
    }
    vec![code, scaled, digits]
}

/// Connection fix hint: 0 tailscale, 1 https, 2 private, 3 generic.
/// Dart computes the tailscale host check; hostname stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn check_fix_code(host_tailscale: bool, is_https: bool, is_private: bool) -> i32 {
    if host_tailscale {
        0
    } else if is_https {
        1
    } else if is_private {
        2
    } else {
        3
    }
}

/// Report summary [failed_index, all_passed]; outcomes are
/// explicitly encoded codes (checking 0, passed 1, failed 2,
/// skipped 3), -1 for a missing stage. Declines ragged input
/// as [-2, 0].
#[flutter_rust_bridge::frb(sync)]
pub fn check_report_plan(outcomes: Vec<i32>) -> Vec<i32> {
    if outcomes.len() != 3 || outcomes.iter().any(|o| !(-1..=3).contains(o)) {
        return vec![-2, 0];
    }
    let failed = outcomes
        .iter()
        .position(|o| *o == 2)
        .map_or(-1, |i| i as i32);
    let all_passed = i32::from(outcomes.iter().all(|o| *o == 1));
    vec![failed, all_passed]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_decisions() {
        assert_eq!(catalog_price_code(false, false, true), 1);
        assert_eq!(catalog_price_code(false, true, true), 0);
        assert_eq!(catalog_price_code(true, true, true), 1);
        assert_eq!(catalog_usage_percent(140.0), 100.0);
        assert!(catalog_usage_percent(f64::NAN).is_nan());
        // Present slug wins; empty/auto slug skips without id fallback.
        assert_eq!(catalog_slug_code(true, false, false, true, false, false), 1);
        assert_eq!(catalog_slug_code(true, true, false, true, false, false), 0);
        assert_eq!(catalog_slug_code(true, false, true, true, false, false), 0);
        assert_eq!(catalog_slug_code(false, true, false, true, false, false), 2);
        assert_eq!(catalog_slug_code(false, true, false, true, false, true), 0);
        assert_eq!(catalog_slug_code(false, true, false, false, true, false), 0);
        assert_eq!(catalog_model_id_code(true, false, true, false), 1);
        assert_eq!(catalog_model_id_code(true, true, true, false), 0);
        assert_eq!(catalog_model_id_code(false, true, true, false), 2);
        assert_eq!(catalog_model_id_code(false, true, false, true), 0);
        assert_eq!(catalog_gateway_only_code(true, false), 1);
        assert_eq!(catalog_gateway_only_code(false, true), 1);
        assert_eq!(catalog_gateway_only_code(false, false), 0);
        assert_eq!(catalog_total_models(true, 5.0, 3), 5.0);
        assert_eq!(catalog_total_models(true, 2.0, 3), 3.0);
        assert_eq!(catalog_trimmed_code(true, false), 1);
        assert_eq!(catalog_trimmed_code(true, true), 0);
        assert_eq!(catalog_trimmed_code(false, true), 0);
        assert_eq!(catalog_name_code(true, false), 1);
        assert_eq!(catalog_name_code(true, true), 0);
        assert_eq!(catalog_name_code(false, true), 0);
        assert_eq!(catalog_can_assign_code(true, false, true, true), 0);
        assert_eq!(catalog_count_plan(true, -4.0), 0.0);
        assert_eq!(catalog_assigned_code(false, false), 1);
        assert_eq!(catalog_assigned_code(true, false), 0);
        assert_eq!(catalog_aux_provider_code(true, false), 1);
        assert_eq!(catalog_aux_provider_code(true, true), 0);
        assert_eq!(catalog_aux_provider_code(false, true), 0);
        assert_eq!(catalog_aux_default_code(true, true), 1);
        assert_eq!(catalog_aux_default_code(true, false), 0);
        assert_eq!(catalog_aux_default_code(false, true), 0);
        assert_eq!(catalog_token_count_plan(999.0), vec![0.0, 999.0, 0.0]);
        assert_eq!(catalog_token_count_plan(1500.0), vec![1.0, 1.5, 1.0]);
        assert_eq!(catalog_token_count_plan(200_000.0), vec![1.0, 200.0, 1.0]);
        assert_eq!(
            catalog_token_count_plan(1_048_576.0),
            vec![2.0, 1.048576, 2.0]
        );
        assert_eq!(catalog_token_count_plan(1.5), vec![-1.0]);
    }

    #[test]
    fn check_decisions() {
        assert_eq!(check_fix_code(true, true, true), 0);
        assert_eq!(check_fix_code(false, true, false), 1);
        assert_eq!(check_fix_code(false, false, true), 2);
        assert_eq!(check_fix_code(false, false, false), 3);
        assert_eq!(check_report_plan(vec![1, 2, 3]), vec![1, 0]);
        assert_eq!(check_report_plan(vec![1, 1, 1]), vec![-1, 1]);
        assert_eq!(check_report_plan(vec![1, -1, 3]), vec![-1, 0]);
        assert_eq!(check_report_plan(vec![1, 2]), vec![-2, 0]);
    }
}
