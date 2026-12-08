//! Context status decisions.
//!
//! Dart keeps preferences, payload maps, reading objects and the
//! original logic as fallback. Only layout, percent, label and
//! source-pick decisions move.

const HIDDEN_BY_DEFAULT: [&str; 5] = [
    "cache-hit-rate",
    "context-usage",
    "running-timer",
    "session-timer",
    "tokens-per-second",
];

/// 1 when the hidden set is exactly the default set.
#[flutter_rust_bridge::frb(sync)]
pub fn status_is_default_code(hidden: Vec<String>) -> i32 {
    if hidden.len() == HIDDEN_BY_DEFAULT.len()
        && HIDDEN_BY_DEFAULT
            .iter()
            .all(|id| hidden.iter().any(|item| item == id))
    {
        1
    } else {
        0
    }
}

/// 1 when a status item is visible.
#[flutter_rust_bridge::frb(sync)]
pub fn status_visible_code(hidden: Vec<String>, id: String) -> i32 {
    if hidden.iter().any(|item| item == &id) {
        0
    } else {
        1
    }
}

/// Derived percent clamped to 0..100, or -1 when not derivable.
/// Counts arrive as f64; huge counts decline via -2.
#[flutter_rust_bridge::frb(sync)]
pub fn context_derived_percent(used: f64, max: f64) -> i32 {
    if used.abs() > 9_007_199_254_740_992.0 || max.abs() > 9_007_199_254_740_992.0 {
        return -2;
    }
    if used < 0.0 || max <= 0.0 {
        return -1;
    }
    ((used / max) * 100.0).round().clamp(0.0, 100.0) as i32
}

/// Reported percent clamped, -1 absent or negative.
#[flutter_rust_bridge::frb(sync)]
pub fn context_reported_percent(reported: f64, present: bool) -> i32 {
    if !present || reported < 0.0 {
        -1
    } else if reported > 100.0 {
        100
    } else {
        reported as i32
    }
}

/// Cache-hit label, empty when absent or non-finite.
#[flutter_rust_bridge::frb(sync)]
pub fn cache_hit_label(pct: f64, present: bool) -> Vec<String> {
    if present && pct.abs() > 9_007_199_254_740_992.0 {
        Vec::new()
    } else if !present || !pct.is_finite() {
        vec![String::new()]
    } else {
        vec![format!("{}%", pct.round() as i64)]
    }
}

/// Throughput label, empty unless positive and finite.
#[flutter_rust_bridge::frb(sync)]
pub fn tokens_per_second_label(tps: f64, present: bool) -> Vec<String> {
    if present && tps.abs() > 9_007_199_254_740_992.0 {
        Vec::new()
    } else if !present || !tps.is_finite() || tps <= 0.0 {
        vec![String::new()]
    } else {
        vec![format!("{} t/s", tps.round() as i64)]
    }
}

/// Duration label exactly as Dart; decline sentinel for huge input.
#[flutter_rust_bridge::frb(sync)]
pub fn format_duration_label(elapsed_ms: f64) -> String {
    if elapsed_ms.abs() > 9_007_199_254_740_992.0 {
        return "-1".to_string();
    }
    let total_seconds: i64 = if elapsed_ms <= 0.0 {
        0
    } else {
        (elapsed_ms as i64) / 1000
    };
    let seconds = total_seconds % 60;
    let minutes = (total_seconds / 60) % 60;
    let hours = total_seconds / 3600;
    if hours > 0 {
        format!("{hours}:{minutes:02}:{seconds:02}")
    } else {
        format!("{minutes}:{seconds:02}")
    }
}

/// Context summary label, empty when counts are unusable.
#[flutter_rust_bridge::frb(sync)]
pub fn context_summary_label(
    used: f64,
    has_used: bool,
    max: f64,
    has_max: bool,
    estimated: bool,
) -> Vec<String> {
    if (has_used && used.abs() > 9_007_199_254_740_992.0)
        || (has_max && max.abs() > 9_007_199_254_740_992.0)
    {
        return Vec::new();
    }
    if !has_max || max <= 0.0 || !has_used || used < 0.0 {
        return vec![String::new()];
    }
    let mark = if estimated { "~" } else { "" };
    vec![format!("{mark}{}/{}", used as i64, max as i64)]
}

/// 1 when a breakdown carries a usable window figure.
#[flutter_rust_bridge::frb(sync)]
pub fn breakdown_window_code(
    usable: bool,
    percent: f64,
    has_percent: bool,
    used: f64,
    has_used: bool,
    max: f64,
    has_max: bool,
) -> i32 {
    if !usable {
        0
    } else if has_percent && percent >= 0.0 {
        1
    } else if has_used && used >= 0.0 && has_max && max > 0.0 {
        1
    } else {
        0
    }
}

/// 0 keep usage reading, 1 take breakdown window.
#[flutter_rust_bridge::frb(sync)]
pub fn resolve_context_code(
    usage_has_window: bool,
    breakdown_has_window: bool,
    prefer_usage: bool,
) -> i32 {
    if !breakdown_has_window || (prefer_usage && usage_has_window) {
        0
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn context_decisions() {
        let defaults: Vec<String> = HIDDEN_BY_DEFAULT.iter().map(|s| s.to_string()).collect();
        assert_eq!(status_is_default_code(defaults.clone()), 1);
        assert_eq!(status_is_default_code(vec!["x".into()]), 0);
        assert_eq!(status_visible_code(defaults, "cache-hit-rate".into()), 0);
        assert_eq!(status_visible_code(vec![], "cache-hit-rate".into()), 1);
        assert_eq!(context_derived_percent(50.0, 200.0), 25);
        assert_eq!(context_derived_percent(300.0, 200.0), 100);
        assert_eq!(context_derived_percent(1.0, 0.0), -1);
        assert_eq!(context_derived_percent(1e20, 2.0), -2);
        assert_eq!(context_reported_percent(150.0, true), 100);
        assert_eq!(context_reported_percent(-1.0, true), -1);
        assert_eq!(cache_hit_label(87.4, true), vec!["87%".to_string()]);
        assert_eq!(cache_hit_label(0.0, false), vec![String::new()]);
        assert_eq!(tokens_per_second_label(42.0, true), vec!["42 t/s".to_string()]);
        assert_eq!(tokens_per_second_label(0.0, true), vec![String::new()]);
        assert_eq!(format_duration_label(65_000.0), "1:05");
        assert_eq!(format_duration_label(3_661_000.0), "1:01:01");
        assert_eq!(format_duration_label(-5.0), "0:00");
        assert_eq!(
            context_summary_label(10.0, true, 100.0, true, true),
            vec!["~10/100".to_string()]
        );
        assert_eq!(
            context_summary_label(0.0, false, 100.0, true, false),
            vec![String::new()]
        );
        assert_eq!(
            breakdown_window_code(true, 0.0, false, 1.0, true, 2.0, true),
            1
        );
        assert_eq!(
            breakdown_window_code(false, 50.0, true, 0.0, false, 0.0, false),
            0
        );
        assert_eq!(resolve_context_code(true, true, true), 0);
        assert_eq!(resolve_context_code(true, true, false), 1);
        assert_eq!(resolve_context_code(false, false, false), 0);
    }
}
