//! Failure-card recovery and rewind-submit pure decisions.
//! Dart keeps the wire maps, objects and the original implementations as
//! fallback. Non-ASCII input declines (-1 / [-2] / ["-1"]) wherever Dart
//! trim/lowercase Unicode semantics could differ.

const ASCII_WS: &[char] = &[' ', '\t', '\n', '\x0b', '\x0c', '\r'];
const MAX_TIMER_DELAY_MS: f64 = 2_147_483_647.0;

const KNOWN_CODES: &[&str] = &[
    "auth", "auth_permanent", "billing", "rate_limit", "upstream_rate_limit",
    "overloaded", "server_error", "timeout", "stream_drop",
    "ssl_cert_verification", "upstream_blocked", "context_overflow",
    "payload_too_large", "model_not_found", "provider_policy_blocked",
    "content_policy_blocked", "format_error", "truncated", "invalid_response",
    "empty_response", "loop_error", "SESSION_NOT_OWNED", "SESSION_OWNER_BUSY",
    "cron_session_read_only", "session_read_only", "workspace_unavailable",
    "launch_credentials_unavailable", "local_runtime_unavailable",
    "SESSION_OWNER_UNCONFIRMED", "agent_init_failed", "disk_full", "no_reply",
    "free_tier_disabled", "free_tier_rate_limited", "free_tier_at_capacity",
    "free_tier_model_not_free", "free_tier_route", "free_tier_outage",
    "free_tier_refused", "usage_window",
];

// RecoveryAction indices, in Dart enum order.
const RETRY: i32 = 0;
const RETRY_AT_RESET: i32 = 1;
const COMPRESS: i32 = 2;
const CHOOSE_MODEL: i32 = 3;
const SWITCH_TO_MODEL: i32 = 4;
const SWITCH_PROVIDER: i32 = 5;
const START_NEW_SESSION: i32 = 6;
const EDIT_MESSAGE: i32 = 7;
const CONTINUE_REPLY: i32 = 8;
const UPDATE_API_KEY: i32 = 9;
const SIGN_IN_AGAIN: i32 = 10;
const SIGN_IN_FREE_TIER: i32 = 11;
const OPEN_BILLING: i32 = 12;
const USE_CREDITS: i32 = 13;
const OPEN_PROVIDER_SETTINGS: i32 = 14;
const OPEN_SETUP_GUIDE_TLS: i32 = 15;
const OPEN_SETUP_GUIDE_LOCAL: i32 = 16;
const OPEN_MODEL_SETTINGS: i32 = 17;
const OPEN_HERMES_FOLDER: i32 = 18;

fn by_code(code: &str) -> Option<(i32, i32)> {
    Some(match code {
        "billing" => (OPEN_BILLING, SWITCH_PROVIDER),
        "content_policy_blocked" => (EDIT_MESSAGE, -1),
        "context_overflow" | "payload_too_large" => (COMPRESS, START_NEW_SESSION),
        "disk_full" => (OPEN_HERMES_FOLDER, RETRY),
        "free_tier_at_capacity" => (SIGN_IN_FREE_TIER, RETRY),
        "format_error" => (SWITCH_PROVIDER, START_NEW_SESSION),
        "free_tier_outage" => (RETRY, -1),
        "model_not_found" => (CHOOSE_MODEL, -1),
        "provider_policy_blocked" => (OPEN_PROVIDER_SETTINGS, CHOOSE_MODEL),
        "SESSION_NOT_OWNED" | "cron_session_read_only" | "session_read_only"
        | "launch_credentials_unavailable" => (START_NEW_SESSION, -1),
        "ssl_cert_verification" => (OPEN_SETUP_GUIDE_TLS, -1),
        "truncated" => (CONTINUE_REPLY, -1),
        "upstream_blocked" => (SWITCH_PROVIDER, -1),
        "agent_init_failed" => (RETRY, OPEN_MODEL_SETTINGS),
        "SESSION_OWNER_BUSY" => (RETRY, -1),
        "SESSION_OWNER_UNCONFIRMED" => (-1, -1),
        "workspace_unavailable" | "loop_error" => (RETRY, START_NEW_SESSION),
        _ => return None,
    })
}

fn provider_url(provider: Option<&str>) -> Option<Option<&'static str>> {
    let provider = provider?;
    if !provider.is_ascii() {
        return None; // decline: Dart toLowerCase is Unicode
    }
    Some(match provider.to_ascii_lowercase().as_str() {
        "openrouter" => Some("https://openrouter.ai/settings/privacy"),
        "nous" => Some("https://portal.nousresearch.com"),
        _ => None,
    })
}

fn retry_delay(has_resets: bool, resets_at: f64, now_ms: f64) -> Option<f64> {
    if !has_resets {
        return None;
    }
    let delay = resets_at * 1000.0 - now_ms;
    if delay <= 0.0 || delay > MAX_TIMER_DELAY_MS {
        None
    } else {
        Some(delay)
    }
}

/// providerSettingsUrl: ["0"] none, ["-1"] decline, ["1", url] value.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_settings_url_plan(provider: Option<String>) -> Vec<String> {
    match provider_url(provider.as_deref()) {
        None if provider.is_some() => vec!["-1".into()],
        None => vec!["0".into()],
        Some(None) => vec!["0".into()],
        Some(Some(url)) => vec!["1".into(), url.into()],
    }
}

/// scheduledRetryDelayMs: [] null, [delay] value.
#[flutter_rust_bridge::frb(sync)]
pub fn scheduled_retry_delay_plan(has_resets: bool, resets_at: f64, now_ms: f64) -> Vec<f64> {
    retry_delay(has_resets, resets_at, now_ms).into_iter().collect()
}

/// showsDiagnostics.
#[flutter_rust_bridge::frb(sync)]
pub fn failure_shows_diagnostics(has_surface: bool, code: String) -> bool {
    !has_surface || code != "usage_window"
}

/// kFailureLayers membership: 1 known, 0 unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn failure_layer_code(layer: String) -> i32 {
    i32::from(matches!(
        layer.as_str(),
        "provider" | "endpoint" | "streaming" | "auth" | "billing" | "gateway"
            | "runtime" | "disk"
    ))
}

/// auth_kind allowlist: 1 keep, 0 null.
#[flutter_rust_bridge::frb(sync)]
pub fn failure_auth_kind_code(auth: Option<String>) -> i32 {
    i32::from(matches!(auth.as_deref(), Some("oauth" | "api_key")))
}

/// usage_limit credits action allowlist: 1 keep, 0 null.
#[flutter_rust_bridge::frb(sync)]
pub fn failure_credits_code(action: Option<String>) -> i32 {
    i32::from(matches!(
        action.as_deref(),
        Some("use_credits" | "add_credits" | "add_credits_and_keep_going")
    ))
}

/// FailureSurface.parse message: ["0"] null, ["-1"] decline, ["1", trimmed].
#[flutter_rust_bridge::frb(sync)]
pub fn failure_message_plan(message: Option<String>) -> Vec<String> {
    let Some(message) = message else {
        return vec!["0".into()];
    };
    let trimmed = message.trim_matches(ASCII_WS);
    if trimmed.chars().next().is_some_and(|c| !c.is_ascii() && c.is_whitespace())
        || trimmed.chars().last().is_some_and(|c| !c.is_ascii() && c.is_whitespace())
    {
        return vec!["-1".into()];
    }
    if trimmed.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), trimmed.into()]
    }
}

/// FailureSurface.parse resets_at/failed_at: [] null, [rounded] value.
/// Caller passes has_num only when the raw value `is num`.
#[flutter_rust_bridge::frb(sync)]
pub fn failure_epoch_plan(has_num: bool, value: f64) -> Vec<f64> {
    if has_num && value.is_finite() && value > 0.0 {
        vec![value.round()]
    } else {
        Vec::new()
    }
}

/// actionsFor: [primary, secondary] RecoveryAction indices (-1 = null),
/// [-2] decline. usage_state: 0 no limit, 1 limit without suggestions,
/// 2 limit with suggestions. auth_kind/credits: "" when null.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn failure_actions_plan(
    has_surface: bool,
    layer: String,
    code: String,
    retryable: bool,
    auth_kind: String,
    provider: Option<String>,
    has_resets: bool,
    resets_at: f64,
    usage_state: i32,
    credits: String,
    now_ms: f64,
) -> Vec<i32> {
    if !has_surface {
        return vec![RETRY, -1];
    }
    if layer == "auth" {
        let primary = if auth_kind == "oauth" && provider.is_some() {
            SIGN_IN_AGAIN
        } else {
            UPDATE_API_KEY
        };
        return vec![primary, RETRY];
    }
    // _endpoint
    if code == "local_runtime_unavailable" {
        return if retryable {
            vec![RETRY, SWITCH_PROVIDER]
        } else {
            vec![SWITCH_PROVIDER, -1]
        };
    }
    if layer == "endpoint" && (code == "timeout" || code == "ssl_cert_verification") {
        return if code == "timeout" {
            vec![RETRY, OPEN_SETUP_GUIDE_LOCAL]
        } else {
            vec![OPEN_SETUP_GUIDE_LOCAL, -1]
        };
    }
    if code == "usage_window" {
        let credit_action = if credits == "use_credits" {
            USE_CREDITS
        } else {
            OPEN_BILLING
        };
        return match usage_state {
            2 => vec![SWITCH_TO_MODEL, credit_action],
            0 => vec![credit_action, CHOOSE_MODEL],
            _ if !has_resets => vec![credit_action, -1],
            _ if resets_at * 1000.0 <= now_ms => vec![credit_action, RETRY],
            _ if retry_delay(has_resets, resets_at, now_ms).is_none() => {
                vec![credit_action, -1]
            }
            _ => vec![credit_action, RETRY_AT_RESET],
        };
    }
    if code == "provider_policy_blocked" {
        match provider_url(provider.as_deref()) {
            None if provider.is_some() => return vec![-2],
            None | Some(None) => return vec![CHOOSE_MODEL, -1],
            Some(Some(_)) => {}
        }
    }
    if KNOWN_CODES.contains(&code.as_str()) {
        if let Some((primary, secondary)) = by_code(&code) {
            return vec![primary, secondary];
        }
    }
    if code.starts_with("free_tier_") {
        return if retryable {
            vec![SIGN_IN_FREE_TIER, RETRY]
        } else {
            vec![SIGN_IN_FREE_TIER, -1]
        };
    }
    if (code == "rate_limit" || code == "upstream_rate_limit")
        && retry_delay(has_resets, resets_at, now_ms).is_some()
    {
        return vec![RETRY_AT_RESET, RETRY];
    }
    if retryable {
        return vec![RETRY, -1];
    }
    let primary = if matches!(layer.as_str(), "auth" | "billing" | "endpoint" | "provider") {
        SWITCH_PROVIDER
    } else {
        -1
    };
    vec![primary, -1]
}

/// isSyntheticRendererId: 1 synthetic, 0 durable.
#[flutter_rust_bridge::frb(sync)]
pub fn synthetic_renderer_code(message_id: Option<String>) -> i32 {
    let Some(id) = message_id.filter(|id| !id.is_empty()) else {
        return 1;
    };
    let prefixed = ["user-", "assistant-", "local-", "run:", "reasoning:"]
        .iter()
        .any(|p| id.starts_with(p));
    let short = id.len() >= 2
        && matches!(id.as_bytes()[0], b'u' | b'a' | b's' | b't')
        && id[1..].bytes().all(|b| b.is_ascii_digit());
    let stamped = {
        let bytes = id.as_bytes();
        let mut i = 0;
        while i < bytes.len() && bytes[i].is_ascii_digit() {
            i += 1;
        }
        let mut ok = false;
        if i > 0 && i < bytes.len() && bytes[i] == b'-' {
            let start = i + 1;
            let mut j = start;
            while j < bytes.len() && bytes[j].is_ascii_digit() {
                j += 1;
            }
            if j > start && j < bytes.len() && bytes[j] == b'-' {
                let rest = &id[j + 1..];
                for role in ["user", "assistant", "tools"] {
                    if let Some(tail) = rest.strip_prefix(role) {
                        // Dart \b: next char must not be an ASCII word char.
                        ok = tail
                            .chars()
                            .next()
                            .is_none_or(|c| !(c.is_ascii_alphanumeric() || c == '_'));
                    }
                }
            }
        }
        ok
    };
    i32::from(prefixed || id.contains("-synthetic-") || short || stamped)
}

/// truncateSubmitParams target: [kind, empty, deep]; kind 0 none (empty
/// params), 1 row_id, 2 message_id, 3 ordinal.
#[flutter_rust_bridge::frb(sync)]
pub fn truncate_params_plan(
    has_ordinal: bool,
    ordinal: f64,
    message_id: Option<String>,
    has_row_id: bool,
    row_id: f64,
    confirm_deep: bool,
) -> Vec<i32> {
    let has_row = has_row_id && row_id > 0.0;
    let has_message = message_id
        .as_deref()
        .is_some_and(|id| !id.is_empty() && synthetic_renderer_code(Some(id.into())) == 0);
    let has_ord = has_ordinal && ordinal >= 0.0;
    if !has_row && !has_message && !has_ord {
        return vec![0, 0, 0];
    }
    let kind = if has_row {
        1
    } else if has_message {
        2
    } else {
        3
    };
    vec![
        kind,
        i32::from(has_ordinal && ordinal == 0.0),
        i32::from(confirm_deep),
    ]
}

/// _parsePositiveInt: [] null, [-1] decline, [value]. kind: 0 other,
/// 1 int (int_value), 2 String (text, Dart int.tryParse parity).
#[flutter_rust_bridge::frb(sync)]
pub fn parse_positive_int_plan(kind: i32, int_value: f64, text: String) -> Vec<f64> {
    match kind {
        1 => {
            if int_value > 0.0 {
                vec![int_value]
            } else {
                Vec::new()
            }
        }
        2 => {
            if !text.is_ascii() {
                return vec![-1.0];
            }
            let trimmed = text.trim_matches(ASCII_WS);
            let (sign, digits) = match trimmed.strip_prefix('-') {
                Some(rest) => (-1i64, rest),
                None => (1i64, trimmed.strip_prefix('+').unwrap_or(trimmed)),
            };
            let parsed = if let Some(hex) = digits
                .strip_prefix("0x")
                .or_else(|| digits.strip_prefix("0X"))
            {
                if hex.is_empty() || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
                    None
                } else {
                    i64::from_str_radix(hex, 16).ok().map(|v| v * sign)
                }
            } else if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
                None
            } else {
                digits.parse::<i64>().ok().map(|v| v * sign)
            };
            match parsed {
                Some(v) if v > 0 && v <= (1i64 << 53) => vec![v as f64],
                Some(v) if v > (1i64 << 53) => vec![-1.0],
                _ => Vec::new(),
            }
        }
        _ => Vec::new(),
    }
}

/// isRejectedDeepTruncatePayload: 1 yes, 0 no.
#[flutter_rust_bridge::frb(sync)]
pub fn rejected_deep_truncate_code(
    has_code: bool,
    code: f64,
    has_deep_key: bool,
    message: String,
) -> i32 {
    i32::from(
        has_code
            && code == 4000.0
            && has_deep_key
            && message.contains("invalid params for prompt.submit: confirm_deep_truncate:"),
    )
}

/// isSessionBusyPayload: 1 busy, 0 no, -1 decline (non-ASCII lowercase).
#[flutter_rust_bridge::frb(sync)]
pub fn session_busy_code(has_code: bool, code: f64, message: String) -> i32 {
    if has_code && code == 4002.0 {
        return 1;
    }
    if !message.is_ascii() {
        return -1;
    }
    let lower = message.to_ascii_lowercase();
    i32::from(lower.contains("session is busy") || lower.contains("session_busy"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan(layer: &str, code: &str, retryable: bool) -> Vec<i32> {
        failure_actions_plan(
            true,
            layer.into(),
            code.into(),
            retryable,
            String::new(),
            None,
            false,
            0.0,
            0,
            String::new(),
            1_000_000.0,
        )
    }

    #[test]
    fn failure_actions() {
        assert_eq!(
            failure_actions_plan(
                false,
                String::new(),
                String::new(),
                true,
                String::new(),
                None,
                false,
                0.0,
                0,
                String::new(),
                0.0
            ),
            vec![RETRY, -1]
        );
        assert_eq!(plan("billing", "billing", false), vec![OPEN_BILLING, SWITCH_PROVIDER]);
        assert_eq!(plan("provider", "context_overflow", true), vec![COMPRESS, START_NEW_SESSION]);
        assert_eq!(plan("gateway", "SESSION_OWNER_UNCONFIRMED", true), vec![-1, -1]);
        assert_eq!(plan("endpoint", "timeout", true), vec![RETRY, OPEN_SETUP_GUIDE_LOCAL]);
        assert_eq!(plan("streaming", "ssl_cert_verification", true), vec![OPEN_SETUP_GUIDE_TLS, -1]);
        assert_eq!(plan("provider", "free_tier_new_thing", true), vec![SIGN_IN_FREE_TIER, RETRY]);
        assert_eq!(plan("provider", "free_tier_new_thing", false), vec![SIGN_IN_FREE_TIER, -1]);
        assert_eq!(plan("runtime", "mystery", false), vec![-1, -1]);
        assert_eq!(plan("provider", "mystery", false), vec![SWITCH_PROVIDER, -1]);
        // rate_limit with a future reset retries at reset; past reset retries.
        let future = failure_actions_plan(
            true, "provider".into(), "rate_limit".into(), true, String::new(),
            None, true, 2000.0, 0, String::new(), 1_000_000.0,
        );
        assert_eq!(future, vec![RETRY_AT_RESET, RETRY]);
        assert_eq!(plan("provider", "rate_limit", true), vec![RETRY, -1]);
        // usage_window branches
        let usage = |state: i32, credits: &str, has: bool, resets: f64| {
            failure_actions_plan(
                true, "billing".into(), "usage_window".into(), true,
                String::new(), None, has, resets, state, credits.into(),
                1_000_000.0,
            )
        };
        assert_eq!(usage(2, "use_credits", false, 0.0), vec![SWITCH_TO_MODEL, USE_CREDITS]);
        assert_eq!(usage(0, "", false, 0.0), vec![OPEN_BILLING, CHOOSE_MODEL]);
        assert_eq!(usage(1, "", false, 0.0), vec![OPEN_BILLING, -1]);
        assert_eq!(usage(1, "", true, 500.0), vec![OPEN_BILLING, RETRY]);
        assert_eq!(usage(1, "", true, 2000.0), vec![OPEN_BILLING, RETRY_AT_RESET]);
        // provider policy: known provider keeps settings, unknown chooses model
        let policy = |provider: Option<&str>| {
            failure_actions_plan(
                true, "provider".into(), "provider_policy_blocked".into(), true,
                String::new(), provider.map(str::to_string), false, 0.0, 0,
                String::new(), 0.0,
            )
        };
        assert_eq!(policy(Some("OpenRouter")), vec![OPEN_PROVIDER_SETTINGS, CHOOSE_MODEL]);
        assert_eq!(policy(Some("acme")), vec![CHOOSE_MODEL, -1]);
        assert_eq!(policy(None), vec![CHOOSE_MODEL, -1]);
        assert_eq!(policy(Some("nöus")), vec![-2]);
        assert_eq!(
            provider_settings_url_plan(Some("NOUS".into())),
            vec!["1".to_string(), "https://portal.nousresearch.com".into()]
        );
        assert_eq!(provider_settings_url_plan(None), vec!["0".to_string()]);
        assert_eq!(scheduled_retry_delay_plan(true, 2000.0, 1_000_000.0), vec![1_000_000.0]);
        assert!(scheduled_retry_delay_plan(true, 500.0, 1_000_000.0).is_empty());
        assert!(failure_shows_diagnostics(false, String::new()));
        assert!(!failure_shows_diagnostics(true, "usage_window".into()));
        assert_eq!(failure_layer_code("disk".into()), 1);
        assert_eq!(failure_layer_code("Disk".into()), 0);
        assert_eq!(failure_message_plan(Some("  hi ".into())), vec!["1".to_string(), "hi".into()]);
        assert_eq!(failure_message_plan(Some(" \u{a0}".into())), vec!["-1".to_string()]);
        assert_eq!(failure_epoch_plan(true, 12.5), vec![13.0]);
        assert!(failure_epoch_plan(true, -1.0).is_empty());
    }

    #[test]
    fn rewind_decisions() {
        for id in [None, Some(""), Some("user-1"), Some("assistant-x"), Some("local-2"),
                   Some("run:3"), Some("reasoning:4"), Some("a-synthetic-b"),
                   Some("u12"), Some("t9"), Some("123-4-user"), Some("123-4-tools!")] {
            assert_eq!(synthetic_renderer_code(id.map(str::to_string)), 1, "{id:?}");
        }
        for id in ["42", "msg_42", "123-4-userx", "x12", "user", "123-4-admin"] {
            assert_eq!(synthetic_renderer_code(Some(id.into())), 0, "{id}");
        }
        assert_eq!(truncate_params_plan(false, 0.0, None, true, 7.0, false), vec![1, 0, 0]);
        assert_eq!(
            truncate_params_plan(true, 0.0, Some("42".into()), false, 0.0, true),
            vec![2, 1, 1]
        );
        assert_eq!(
            truncate_params_plan(true, 3.0, Some("user-1".into()), false, 0.0, false),
            vec![3, 0, 0]
        );
        assert_eq!(truncate_params_plan(false, 0.0, None, false, 0.0, true), vec![0, 0, 0]);
        assert_eq!(parse_positive_int_plan(1, 5.0, String::new()), vec![5.0]);
        assert_eq!(parse_positive_int_plan(2, 0.0, " 0x1F ".into()), vec![31.0]);
        assert_eq!(parse_positive_int_plan(2, 0.0, "+12".into()), vec![12.0]);
        assert!(parse_positive_int_plan(2, 0.0, "-3".into()).is_empty());
        assert!(parse_positive_int_plan(2, 0.0, "1.5".into()).is_empty());
        assert_eq!(parse_positive_int_plan(2, 0.0, "١٢".into()), vec![-1.0]);
        assert_eq!(
            rejected_deep_truncate_code(
                true, 4000.0, true,
                "invalid params for prompt.submit: confirm_deep_truncate: x".into()
            ),
            1
        );
        assert_eq!(session_busy_code(true, 4002.0, String::new()), 1);
        assert_eq!(session_busy_code(false, 0.0, "Session_Busy".into()), 1);
        assert_eq!(session_busy_code(false, 0.0, "büsy".into()), -1);
        assert_eq!(session_busy_code(false, 0.0, "nope".into()), 0);
    }
}
