//! Provider subscription usage plans.
//!
//! Map parsing, DateTime and Dart originals stay in Dart.

/// Dart `subscriptionUsageProvider`: 1 openai-codex,
/// 2 anthropic, 0 no subscription identity.
#[flutter_rust_bridge::frb(sync)]
pub fn subscription_usage_provider_code(provider_id: String) -> i32 {
    match provider_id.as_str() {
        "openai" | "openai-codex" => 1,
        "anthropic" => 2,
        _ => 0,
    }
}

/// Dart percent handling: finite values clamped to 0..100,
/// non-finite declines None so Dart keeps its null.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_usage_percent_plan(percent: f64) -> Option<f64> {
    percent.is_finite().then(|| percent.clamp(0.0, 100.0))
}

/// Dart `remainingPercent`: 100 minus used, non-finite
/// declines None.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_usage_remaining_plan(used_percent: f64) -> Option<f64> {
    used_percent.is_finite().then(|| 100.0 - used_percent)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn provider_usage_matches_dart() {
        assert_eq!(subscription_usage_provider_code("openai".into()), 1);
        assert_eq!(subscription_usage_provider_code("openai-codex".into()), 1);
        assert_eq!(subscription_usage_provider_code("anthropic".into()), 2);
        assert_eq!(subscription_usage_provider_code("other".into()), 0);
        assert_eq!(provider_usage_percent_plan(150.0), Some(100.0));
        assert_eq!(provider_usage_percent_plan(-5.0), Some(0.0));
        assert_eq!(provider_usage_percent_plan(f64::NAN), None);
        assert_eq!(provider_usage_remaining_plan(30.0), Some(70.0));
        assert_eq!(provider_usage_remaining_plan(f64::INFINITY), None);
    }
}
