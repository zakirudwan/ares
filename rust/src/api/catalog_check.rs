//! Model-catalog and connection-check decisions. Dart keeps maps,
//! objects, l10n and originals as fallback; non-ASCII text declines
//! where Dart Unicode trim/lowercase must stay exact.

const LIMIT: f64 = 9_007_199_254_740_992.0;

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

fn price_text(has: bool, value: &str) -> Option<String> {
    if !has {
        return Some(String::new());
    }
    if !value.is_ascii() {
        return None;
    }
    let trimmed = trim_ascii(value);
    Some(if trimmed == "?" {
        String::new()
    } else {
        trimmed.to_string()
    })
}

/// Price: ["0"] unknown, ["1", input, output, cache, free], ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_price_plan(
    has_input: bool,
    input: String,
    has_output: bool,
    output: String,
    has_cache: bool,
    cache: String,
    free: bool,
) -> Vec<String> {
    let (Some(input), Some(output), Some(cache)) = (
        price_text(has_input, &input),
        price_text(has_output, &output),
        price_text(has_cache, &cache),
    ) else {
        return vec!["-1".into()];
    };
    if !free && input.is_empty() && output.is_empty() {
        return vec!["0".into()];
    }
    vec![
        "1".into(),
        input,
        output,
        cache,
        if free { "1".into() } else { "0".into() },
    ]
}

/// Usage percent clamped 0..100; NaN declines (Dart fallback).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_usage_percent(value: f64) -> f64 {
    if value.is_nan() {
        return f64::NAN;
    }
    value.clamp(0.0, 100.0)
}

/// Provider slug: ["1", slug] keep, ["0"] skip (empty or auto).
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_slug_plan(has_slug: bool, slug: String, has_id: bool, id: String) -> Vec<String> {
    let slug = if has_slug {
        slug
    } else if has_id {
        id
    } else {
        String::new()
    };
    if slug.is_empty() || slug == "auto" {
        vec!["0".into()]
    } else {
        vec!["1".into(), slug]
    }
}

/// Model id: ["1", id] keep, ["0"] skip empty.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_model_id_plan(has_string: bool, string_id: String, has_map_id: bool, map_id: String) -> Vec<String> {
    let id = if has_string {
        string_id
    } else if has_map_id {
        map_id
    } else {
        String::new()
    };
    if id.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), id]
    }
}

/// Gateway-only: 1 yes, 0 no, -1 decline non-ASCII slug.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_gateway_only_code(unnamed: bool, slug: String) -> i32 {
    if unnamed {
        return 1;
    }
    if !slug.is_ascii() {
        return -1;
    }
    i32::from(
        trim_ascii(&slug)
            .to_ascii_lowercase()
            .starts_with("custom:"),
    )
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

/// Trimmed text: ["1", text], ["0"] empty/absent, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_trimmed_plan(has_value: bool, value: String) -> Vec<String> {
    if !has_value {
        return vec!["0".into()];
    }
    if !value.is_ascii() {
        return vec!["-1".into()];
    }
    let trimmed = trim_ascii(&value);
    if trimmed.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), trimmed.to_string()]
    }
}

/// Provider display name: trimmed name or slug; ["-1"] declines.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_name_plan(has_name: bool, name: String, slug: String) -> Vec<String> {
    match catalog_trimmed_plan(has_name, name).as_slice() {
        [code, text] if code == "1" => vec!["1".into(), text.clone()],
        [code] if code == "0" => vec!["1".into(), slug],
        _ => vec!["-1".into()],
    }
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
pub fn catalog_assigned_code(provider: String, model: String) -> i32 {
    i32::from(!provider.is_empty() && !model.is_empty())
}

/// Aux provider: the string itself, or auto when absent/empty.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aux_provider(has_provider: bool, provider: String) -> String {
    if has_provider && !provider.is_empty() {
        provider
    } else {
        "auto".into()
    }
}

/// Aux endpoint: own base URL or unnamed-endpoint provider.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aux_endpoint_code(has_base_url: bool, unnamed: bool) -> i32 {
    i32::from(has_base_url || unnamed)
}

/// Aux uses default: provider auto and no model.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_aux_default_code(provider: String, model: String) -> i32 {
    i32::from(provider == "auto" && model.is_empty())
}

fn compact(value: f64, digits: u32) -> Option<String> {
    let scale = 10f64.powi(digits as i32);
    let scaled = value * scale;
    // Dart toStringAsFixed rounds the exact binary value; near a
    // half-step the two roundings can differ, so decline there.
    if (scaled.fract() - 0.5).abs() < 1e-9 {
        return None;
    }
    let rounded = scaled.round() / scale;
    let text = format!("{:.*}", digits as usize, rounded);
    if text.contains('.') {
        let trimmed = text.trim_end_matches('0').trim_end_matches('.');
        Some(trimmed.to_string())
    } else {
        Some(text)
    }
}

/// Token count: ["0", n] plain, ["1", x] thousands, ["2", x]
/// millions, ["-1"] decline. Dart applies the l10n wrapper.
#[flutter_rust_bridge::frb(sync)]
pub fn catalog_token_count_plan(n: f64) -> Vec<String> {
    if !n.is_finite() || n.abs() > LIMIT || n.fract() != 0.0 {
        return vec!["-1".into()];
    }
    if n >= 1_000_000.0 {
        return match compact(n / 1_000_000.0, 2) {
            Some(text) => vec!["2".into(), text],
            None => vec!["-1".into()],
        };
    }
    if n >= 1000.0 {
        return match compact(n / 1000.0, 1) {
            Some(text) => vec!["1".into(), text],
            None => vec!["-1".into()],
        };
    }
    vec!["0".into(), format!("{}", n as i64)]
}

/// Connection fix hint: 0 tailscale, 1 https, 2 private, 3 generic.
#[flutter_rust_bridge::frb(sync)]
pub fn check_fix_code(host: String, is_https: bool, is_private: bool) -> i32 {
    if host.ends_with(".ts.net") || host.starts_with("100.") {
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
/// CheckOutcome indexes (checking 0, passed 1, failed 2, skipped 3),
/// -1 for a missing stage. Declines ragged input as [-2, 0].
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
        assert_eq!(
            catalog_price_plan(true, " $3 ".into(), true, "?".into(), false, "".into(), false),
            vec!["1", "$3", "", "", "0"]
        );
        assert_eq!(
            catalog_price_plan(false, "".into(), false, "".into(), false, "".into(), false),
            vec!["0"]
        );
        assert_eq!(catalog_usage_percent(140.0), 100.0);
        assert!(catalog_usage_percent(f64::NAN).is_nan());
        assert_eq!(catalog_slug_plan(false, "".into(), true, "auto".into()), vec!["0"]);
        assert_eq!(
            catalog_slug_plan(true, "openai".into(), false, "".into()),
            vec!["1", "openai"]
        );
        assert_eq!(catalog_gateway_only_code(false, " Custom:x ".into()), 1);
        assert_eq!(catalog_gateway_only_code(false, "openai".into()), 0);
        assert_eq!(catalog_total_models(true, 5.0, 3), 5.0);
        assert_eq!(catalog_total_models(true, 2.0, 3), 3.0);
        assert_eq!(catalog_name_plan(true, "  ".into(), "slug".into()), vec!["1", "slug"]);
        assert_eq!(catalog_can_assign_code(true, false, true, true), 0);
        assert_eq!(catalog_count_plan(true, -4.0), 0.0);
        assert_eq!(catalog_aux_provider(true, "".into()), "auto");
        assert_eq!(catalog_token_count_plan(200_000.0), vec!["1", "200"]);
        assert_eq!(catalog_token_count_plan(1_048_576.0), vec!["2", "1.05"]);
        assert_eq!(catalog_token_count_plan(999.0), vec!["0", "999"]);
        assert_eq!(catalog_token_count_plan(1500.0), vec!["1", "1.5"]);
    }

    #[test]
    fn check_decisions() {
        assert_eq!(check_fix_code("box.ts.net".into(), true, true), 0);
        assert_eq!(check_fix_code("100.64.0.1".into(), false, true), 0);
        assert_eq!(check_fix_code("example.com".into(), true, false), 1);
        assert_eq!(check_fix_code("192.168.1.2".into(), false, true), 2);
        assert_eq!(check_fix_code("example.com".into(), false, false), 3);
        assert_eq!(check_report_plan(vec![1, 2, 3]), vec![1, 0]);
        assert_eq!(check_report_plan(vec![1, 1, 1]), vec![-1, 1]);
        assert_eq!(check_report_plan(vec![1, -1, 3]), vec![-1, 0]);
        assert_eq!(check_report_plan(vec![1, 2]), vec![-2, 0]);
    }
}
