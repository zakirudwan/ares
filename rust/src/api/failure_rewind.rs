//! Failure-card recovery and rewind-submit pure decisions.
//! Dart keeps the wire maps, objects, all text/ids and the original
//! implementations as fallback. Only flags/codes/indices/numbers cross;
//! Dart computes text predicates (trim/lowercase/contains/regex/set
//! membership) itself. Decline is [-2] for an index/mode outside its
//! range or a flag combination the Dart caller cannot produce.

const MAX_TIMER_DELAY_MS: f64 = 2_147_483_647.0;

// Layer indices mirror kFailureLayers order in
// lib/core/composer/failure_recovery.dart (provider 0, endpoint 1,
// streaming 2, auth 3, billing 4, gateway 5, runtime 6, disk 7);
// -1 = unknown layer. The Dart list and this table must stay in sync
// (pinned by test/failure_card_switch_note_test.dart).
const LAYER_PROVIDER: i32 = 0;
const LAYER_ENDPOINT: i32 = 1;
const LAYER_AUTH: i32 = 3;
const LAYER_BILLING: i32 = 4;

// Code indices mirror kKnownFailureCodes order in
// lib/core/composer/failure_recovery.dart; -1 = unknown code. Only
// the indices this decision branches on are named; by_code_index
// covers the rest. Keep in sync with the Dart list (same pin test).
const CODE_BILLING: i32 = 2;
const CODE_RATE_LIMIT: i32 = 3;
const CODE_UPSTREAM_RATE_LIMIT: i32 = 4;
const CODE_TIMEOUT: i32 = 7;
const CODE_SSL: i32 = 9;
const CODE_PROVIDER_POLICY: i32 = 14;
const CODE_LOCAL_RUNTIME: i32 = 27;
const CODE_OWNER_UNCONFIRMED: i32 = 28;
const CODE_FREE_TIER_FIRST: i32 = 32;
const CODE_FREE_TIER_LAST: i32 = 38;
const CODE_USAGE_WINDOW: i32 = 39;
const KNOWN_CODE_COUNT: i32 = 40;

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

/// Known-code action pair by kKnownFailureCodes index (see above):
/// billing 2, ssl 9, upstream_blocked 10, context_overflow 11,
/// payload_too_large 12, model_not_found 13, provider_policy 14,
/// content_policy 15, format_error 16, truncated 17, loop_error 20,
/// SESSION_NOT_OWNED 21, SESSION_OWNER_BUSY 22,
/// cron_session_read_only 23, session_read_only 24,
/// workspace_unavailable 25, launch_credentials 26,
/// SESSION_OWNER_UNCONFIRMED 28, agent_init_failed 29, disk_full 30,
/// free_tier_at_capacity 34, free_tier_outage 37.
fn by_code_index(code_index: i32) -> Option<(i32, i32)> {
    Some(match code_index {
        CODE_BILLING => (OPEN_BILLING, SWITCH_PROVIDER),
        15 => (EDIT_MESSAGE, -1),
        11 | 12 => (COMPRESS, START_NEW_SESSION),
        30 => (OPEN_HERMES_FOLDER, RETRY),
        34 => (SIGN_IN_FREE_TIER, RETRY),
        16 => (SWITCH_PROVIDER, START_NEW_SESSION),
        37 => (RETRY, -1),
        13 => (CHOOSE_MODEL, -1),
        CODE_PROVIDER_POLICY => (OPEN_PROVIDER_SETTINGS, CHOOSE_MODEL),
        21 | 23 | 24 | 26 => (START_NEW_SESSION, -1),
        CODE_SSL => (OPEN_SETUP_GUIDE_TLS, -1),
        17 => (CONTINUE_REPLY, -1),
        10 => (SWITCH_PROVIDER, -1),
        29 => (RETRY, OPEN_MODEL_SETTINGS),
        22 => (RETRY, -1),
        CODE_OWNER_UNCONFIRMED => (-1, -1),
        25 | 20 => (RETRY, START_NEW_SESSION),
        _ => return None,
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

/// scheduledRetryDelayMs: [] null, [delay] value.
#[flutter_rust_bridge::frb(sync)]
pub fn scheduled_retry_delay_plan(has_resets: bool, resets_at: f64, now_ms: f64) -> Vec<f64> {
    retry_delay(has_resets, resets_at, now_ms).into_iter().collect()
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
/// [-2] decline. Dart sends layer/code indices into kFailureLayers /
/// kKnownFailureCodes (-1 unknown) plus text-derived flags:
/// is_free_tier_prefix (code startsWith free_tier_), auth_is_oauth,
/// has_provider, has_provider_url (providerSettingsUrl() != null in
/// Dart), credits_is_use_credits. usage_state: 0 no limit, 1 limit
/// without suggestions, 2 limit with suggestions.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn failure_actions_plan(
    has_surface: bool,
    layer_index: i32,
    code_index: i32,
    is_free_tier_prefix: bool,
    retryable: bool,
    auth_is_oauth: bool,
    has_provider: bool,
    has_provider_url: bool,
    has_resets: bool,
    resets_at: f64,
    usage_state: i32,
    credits_is_use_credits: bool,
    now_ms: f64,
) -> Vec<i32> {
    let known_free_tier = (CODE_FREE_TIER_FIRST..=CODE_FREE_TIER_LAST).contains(&code_index);
    if !(-1..=7).contains(&layer_index)
        || !(-1..KNOWN_CODE_COUNT).contains(&code_index)
        || !(0..=2).contains(&usage_state)
        || (!has_provider && has_provider_url)
        // The prefix flag and a known code index come from the same
        // Dart code string, so they must agree.
        || (code_index >= 0 && is_free_tier_prefix != known_free_tier)
    {
        return vec![-2];
    }
    if !has_surface {
        return vec![RETRY, -1];
    }
    if layer_index == LAYER_AUTH {
        let primary = if auth_is_oauth && has_provider {
            SIGN_IN_AGAIN
        } else {
            UPDATE_API_KEY
        };
        return vec![primary, RETRY];
    }
    // _endpoint
    if code_index == CODE_LOCAL_RUNTIME {
        return if retryable {
            vec![RETRY, SWITCH_PROVIDER]
        } else {
            vec![SWITCH_PROVIDER, -1]
        };
    }
    if layer_index == LAYER_ENDPOINT && (code_index == CODE_TIMEOUT || code_index == CODE_SSL) {
        return if code_index == CODE_TIMEOUT {
            vec![RETRY, OPEN_SETUP_GUIDE_LOCAL]
        } else {
            vec![OPEN_SETUP_GUIDE_LOCAL, -1]
        };
    }
    if code_index == CODE_USAGE_WINDOW {
        let credit_action = if credits_is_use_credits {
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
    if code_index == CODE_PROVIDER_POLICY && !has_provider_url {
        return vec![CHOOSE_MODEL, -1];
    }
    if code_index >= 0 {
        if let Some((primary, secondary)) = by_code_index(code_index) {
            return vec![primary, secondary];
        }
    }
    if is_free_tier_prefix {
        return if retryable {
            vec![SIGN_IN_FREE_TIER, RETRY]
        } else {
            vec![SIGN_IN_FREE_TIER, -1]
        };
    }
    if (code_index == CODE_RATE_LIMIT || code_index == CODE_UPSTREAM_RATE_LIMIT)
        && retry_delay(has_resets, resets_at, now_ms).is_some()
    {
        return vec![RETRY_AT_RESET, RETRY];
    }
    if retryable {
        return vec![RETRY, -1];
    }
    let primary = if matches!(
        layer_index,
        LAYER_AUTH | LAYER_BILLING | LAYER_ENDPOINT | LAYER_PROVIDER
    ) {
        SWITCH_PROVIDER
    } else {
        -1
    };
    vec![primary, -1]
}

/// truncateSubmitParams target: [kind, empty, deep]; kind 0 none (empty
/// params), 1 row_id, 2 message_id, 3 ordinal. Dart passes
/// has_durable_message (non-empty and not a synthetic renderer id,
/// judged by the Dart regex original); the message_id itself and the
/// synthetic check stay in Dart. A positive row_id wins over message
/// and ordinal; ordinal 0 sets the empty flag.
#[flutter_rust_bridge::frb(sync)]
pub fn truncate_params_plan(
    has_ordinal: bool,
    ordinal: f64,
    has_durable_message: bool,
    has_row_id: bool,
    row_id: f64,
    confirm_deep: bool,
) -> Vec<i32> {
    let has_row = has_row_id && row_id > 0.0;
    let has_ord = has_ordinal && ordinal >= 0.0;
    if !has_row && !has_durable_message && !has_ord {
        return vec![0, 0, 0];
    }
    let kind = if has_row {
        1
    } else if has_durable_message {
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

/// isRejectedDeepTruncatePayload: 1 yes, 0 no. Dart passes
/// message_contains_literal for the exact confirm_deep_truncate
/// prefix; code 4000 and the deep key are both required.
#[flutter_rust_bridge::frb(sync)]
pub fn rejected_deep_truncate_code(
    has_code: bool,
    code: f64,
    has_deep_key: bool,
    message_contains_literal: bool,
) -> i32 {
    i32::from(has_code && code == 4000.0 && has_deep_key && message_contains_literal)
}

/// isSessionBusyPayload: 1 busy, 0 no. Code 4002 wins; Dart passes
/// the two lowercase-contains flags for the message text.
#[flutter_rust_bridge::frb(sync)]
pub fn session_busy_code(
    has_code: bool,
    code: f64,
    message_contains_session_is_busy: bool,
    message_contains_session_busy: bool,
) -> i32 {
    i32::from(
        (has_code && code == 4002.0)
            || message_contains_session_is_busy
            || message_contains_session_busy,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    // Layer/code indices per the Dart lists (see module constants).
    fn plan(layer_index: i32, code_index: i32, retryable: bool) -> Vec<i32> {
        failure_actions_plan(
            true,
            layer_index,
            code_index,
            (CODE_FREE_TIER_FIRST..=CODE_FREE_TIER_LAST).contains(&code_index),
            retryable,
            false,
            false,
            false,
            false,
            0.0,
            0,
            false,
            1_000_000.0,
        )
    }

    #[test]
    fn failure_actions() {
        assert_eq!(
            failure_actions_plan(
                false, -1, -1, false, true, false, false, false, false, 0.0, 0,
                false, 0.0
            ),
            vec![RETRY, -1]
        );
        // billing layer/code, provider context_overflow,
        // SESSION_OWNER_UNCONFIRMED, endpoint timeout, streaming ssl.
        assert_eq!(plan(4, 2, false), vec![OPEN_BILLING, SWITCH_PROVIDER]);
        assert_eq!(plan(0, 11, true), vec![COMPRESS, START_NEW_SESSION]);
        assert_eq!(plan(5, 28, true), vec![-1, -1]);
        assert_eq!(plan(1, 7, true), vec![RETRY, OPEN_SETUP_GUIDE_LOCAL]);
        assert_eq!(plan(2, 9, true), vec![OPEN_SETUP_GUIDE_TLS, -1]);
        // Unknown free_tier_* code (index -1, prefix flag set).
        let free = |retryable: bool| {
            failure_actions_plan(
                true, 0, -1, true, retryable, false, false, false, false, 0.0,
                0, false, 0.0,
            )
        };
        assert_eq!(free(true), vec![SIGN_IN_FREE_TIER, RETRY]);
        assert_eq!(free(false), vec![SIGN_IN_FREE_TIER, -1]);
        // Known free_tier_at_capacity keeps its by-code pair even when
        // not retryable; free_tier_outage retries alone.
        assert_eq!(plan(0, 34, false), vec![SIGN_IN_FREE_TIER, RETRY]);
        assert_eq!(plan(0, 37, false), vec![RETRY, -1]);
        assert_eq!(plan(6, -1, false), vec![-1, -1]);
        assert_eq!(plan(0, -1, false), vec![SWITCH_PROVIDER, -1]);
        assert_eq!(plan(-1, -1, false), vec![-1, -1]);
        // Auth layer beats everything; oauth+provider signs in again.
        let auth = |oauth: bool, provider: bool| {
            failure_actions_plan(
                true, 3, 27, false, true, oauth, provider, false, false, 0.0,
                0, false, 0.0,
            )
        };
        assert_eq!(auth(true, true), vec![SIGN_IN_AGAIN, RETRY]);
        assert_eq!(auth(true, false), vec![UPDATE_API_KEY, RETRY]);
        assert_eq!(auth(false, true), vec![UPDATE_API_KEY, RETRY]);
        // local_runtime_unavailable outside the auth layer.
        assert_eq!(plan(6, 27, true), vec![RETRY, SWITCH_PROVIDER]);
        assert_eq!(plan(6, 27, false), vec![SWITCH_PROVIDER, -1]);
        // rate_limit with a future reset retries at reset; no reset retries.
        let future = failure_actions_plan(
            true, 0, 3, false, true, false, false, false, true, 2000.0, 0,
            false, 1_000_000.0,
        );
        assert_eq!(future, vec![RETRY_AT_RESET, RETRY]);
        assert_eq!(plan(0, 3, true), vec![RETRY, -1]);
        // usage_window branches
        let usage = |state: i32, credits: bool, has: bool, resets: f64| {
            failure_actions_plan(
                true, 4, 39, false, true, false, false, false, has, resets,
                state, credits, 1_000_000.0,
            )
        };
        assert_eq!(usage(2, true, false, 0.0), vec![SWITCH_TO_MODEL, USE_CREDITS]);
        assert_eq!(usage(0, false, false, 0.0), vec![OPEN_BILLING, CHOOSE_MODEL]);
        assert_eq!(usage(1, false, false, 0.0), vec![OPEN_BILLING, -1]);
        assert_eq!(usage(1, false, true, 500.0), vec![OPEN_BILLING, RETRY]);
        assert_eq!(usage(1, false, true, 2000.0), vec![OPEN_BILLING, RETRY_AT_RESET]);
        // provider policy: known provider url keeps settings, else model.
        let policy = |provider: bool, url: bool| {
            failure_actions_plan(
                true, 0, 14, false, true, false, provider, url, false, 0.0, 0,
                false, 0.0,
            )
        };
        assert_eq!(policy(true, true), vec![OPEN_PROVIDER_SETTINGS, CHOOSE_MODEL]);
        assert_eq!(policy(true, false), vec![CHOOSE_MODEL, -1]);
        assert_eq!(policy(false, false), vec![CHOOSE_MODEL, -1]);
        // Declines: index/mode out of range, impossible flag combos.
        assert_eq!(plan(8, 2, false), vec![-2]);
        assert_eq!(plan(-2, 2, false), vec![-2]);
        assert_eq!(plan(0, 40, false), vec![-2]);
        assert_eq!(plan(0, -2, false), vec![-2]);
        assert_eq!(
            failure_actions_plan(
                true, 4, 39, false, true, false, false, false, false, 0.0, 3,
                false, 0.0
            ),
            vec![-2]
        );
        assert_eq!(policy(false, true), vec![-2]);
        // Prefix flag disagreeing with a known code index declines.
        assert_eq!(
            failure_actions_plan(
                true, 0, 2, true, true, false, false, false, false, 0.0, 0,
                false, 0.0
            ),
            vec![-2]
        );
        assert_eq!(
            failure_actions_plan(
                true, 0, 34, false, true, false, false, false, false, 0.0, 0,
                false, 0.0
            ),
            vec![-2]
        );
        assert_eq!(scheduled_retry_delay_plan(true, 2000.0, 1_000_000.0), vec![1_000_000.0]);
        assert!(scheduled_retry_delay_plan(true, 500.0, 1_000_000.0).is_empty());
        assert_eq!(failure_epoch_plan(true, 12.5), vec![13.0]);
        assert!(failure_epoch_plan(true, -1.0).is_empty());
    }

    #[test]
    fn rewind_decisions() {
        assert_eq!(truncate_params_plan(false, 0.0, false, true, 7.0, false), vec![1, 0, 0]);
        // Row wins over durable message and ordinal 0; empty flag set.
        assert_eq!(
            truncate_params_plan(true, 0.0, true, true, 7.0, true),
            vec![1, 1, 1]
        );
        assert_eq!(
            truncate_params_plan(true, 0.0, true, false, 0.0, true),
            vec![2, 1, 1]
        );
        assert_eq!(
            truncate_params_plan(true, 3.0, false, false, 0.0, false),
            vec![3, 0, 0]
        );
        assert_eq!(truncate_params_plan(false, 0.0, false, false, 0.0, true), vec![0, 0, 0]);
        assert_eq!(rejected_deep_truncate_code(true, 4000.0, true, true), 1);
        assert_eq!(rejected_deep_truncate_code(true, 4000.0, false, true), 0);
        assert_eq!(rejected_deep_truncate_code(false, 4000.0, true, true), 0);
        assert_eq!(rejected_deep_truncate_code(true, 4001.0, true, true), 0);
        assert_eq!(rejected_deep_truncate_code(true, 4000.0, true, false), 0);
        assert_eq!(session_busy_code(true, 4002.0, false, false), 1);
        assert_eq!(session_busy_code(false, 0.0, false, true), 1);
        assert_eq!(session_busy_code(false, 0.0, true, false), 1);
        assert_eq!(session_busy_code(false, 0.0, false, false), 0);
    }
}
