//! Stateful decision plans for `remote_model_admin.dart`.
//! Flag/code/count only: secret values, env keys, endpoint/session/
//! charge ids, amounts and profile names never cross (only the
//! trimmed secret length as a count); Dart computes trim/regex/
//! contains/equality flags with guarded short-circuit and executes
//! every request. A plan of -1 declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}


plan!(
    /// Profile query/body inclusion: 0 omit, 1 include profile
    /// (no trim: a spaces-only profile passes, as the original).
    /// profile_empty is guarded by has_profile.
    rma_profile_query(has_profile: bool, profile_empty: bool) {
        if profile_empty && !has_profile { return -1; }
        i64::from(has_profile && !profile_empty)
    }
);
plan!(
    /// Exchange HTTP verdict: 0 throw httpError, 1 continue
    /// (200 <= code < 300). A negative status code declines.
    rma_exchange_status(status_code: i64) {
        if status_code < 0 { return -1; }
        i64::from((200..300).contains(&status_code))
    }
);
plan!(
    /// Exchange shape. Phase 0: flag body trim-empty; 0 decode,
    /// 1 return {}. Phase 1: flag decoded is Map; 0 throw
    /// responseShape, 1 map entries. Decode and its catch stay in
    /// Dart between the phases. Other phases decline.
    rma_exchange_shape(phase: i64, flag: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        i64::from(flag)
    }
);
plan!(
    /// RPC envelope: 0 return the response as-is, 1 handle the
    /// envelope. has_result is guarded by !has_jsonrpc, rpc_error
    /// by !has_jsonrpc && !has_result.
    rma_envelope(has_jsonrpc: bool, has_result: bool, rpc_error: bool) {
        if has_result && has_jsonrpc { return -1; }
        if rpc_error && (has_jsonrpc || has_result) { return -1; }
        i64::from(has_jsonrpc || has_result || rpc_error)
    }
);
plan!(
    /// RPC error: 0 continue to result, 1 throw
    /// operationUnavailable (-32601, checked first), 2 throw
    /// server(message), 3 throw requestRefused. error_is_map is
    /// guarded by has_error, code_method_missing by error_is_map.
    rma_call_error(has_error: bool, error_is_map: bool, code_method_missing: bool) {
        if error_is_map && !has_error { return -1; }
        if code_method_missing && !error_is_map { return -1; }
        if code_method_missing { 1 }
        else if has_error { if error_is_map { 2 } else { 3 } } else { 0 }
    }
);
plan!(
    /// RPC result shape: 0 throw responseShape, 1 return the map.
    rma_call_result(result_is_map: bool) { i64::from(result_is_map) }
);
plan!(
    /// ok == false sites: 0 pass (a non-bool/null ok passes, the
    /// original quirk), 1 throw the site failure chosen in Dart.
    rma_ok_false(ok_is_false: bool) { i64::from(ok_is_false) }
);
plan!(
    /// ok != true sites: 0 throw the site failure, 1 pass (a
    /// null/non-bool ok fails here, the opposite quirk).
    rma_ok_true(ok_is_true: bool) { i64::from(ok_is_true) }
);
plan!(
    /// saveKey gate: 0 throw keyRequired, 1 PUT env. The key
    /// regex and trims stay in Dart; secret_empty/secret_len are
    /// evaluated only when key_regex_ok (secret_len sent as 0
    /// otherwise) and the trimmed secret is at most 4096. A
    /// negative secret_len declines; the secret never crosses.
    rma_save_key(key_regex_ok: bool, secret_empty: bool, secret_len: i64) {
        if secret_len < 0 { return -1; }
        if secret_empty && secret_len != 0 { return -1; }
        if secret_len != 0 && !key_regex_ok { return -1; }
        if secret_empty && !key_regex_ok { return -1; }
        i64::from(key_regex_ok && !secret_empty && secret_len <= 4096)
    }
);
plan!(
    /// Regex gate (clearKey key trimmed, endpoint id untrimmed,
    /// per site in Dart): 0 throw the site failure, 1 continue.
    rma_regex_gate(regex_ok: bool) { i64::from(regex_ok) }
);
plan!(
    /// activateEndpoint result: 0 throw endpointActivateFailed,
    /// 1 pass. model_is_string is guarded by ok_true.
    rma_activate_result(ok_true: bool, model_is_string: bool) {
        if model_is_string && !ok_true { return -1; }
        i64::from(model_is_string)
    }
);
plan!(
    /// Profile row: 0 throw profileRouteRequired (empty or
    /// > 128), 1 throw profileRouteUnique, 2 add the row. Dart
    /// checks contains, validates this plan, and only then adds
    /// the name to the set. name_len is sent as 0 when empty;
    /// already_present is guarded by a valid name. A negative
    /// name_len declines.
    rma_profile_row(name_empty: bool, name_len: i64, already_present: bool) {
        if name_len < 0 { return -1; }
        if name_empty && name_len != 0 { return -1; }
        if already_present && (name_empty || name_len > 128) { return -1; }
        if name_empty || name_len > 128 { 0 } else if already_present { 1 } else { 2 }
    }
);
plan!(
    /// Default profile: 0 throw profileRouteDefaultInvalid,
    /// 1 continue. default_in_names is guarded by has_default
    /// (the default is not trimmed, the original quirk).
    rma_profile_default(has_default: bool, default_in_names: bool) {
        if default_in_names && !has_default { return -1; }
        i64::from(!has_default || default_in_names)
    }
);
plan!(
    /// Preset mask: 1 call reasoning, 2 call fast (awaited in
    /// that order in Dart, after checkedSessionId).
    rma_preset_mask(has_effort: bool, has_fast: bool) {
        i64::from(has_effort) | i64::from(has_fast) << 1
    }
);
plan!(
    /// buyCredits gate (synchronous, before any call): 0 throw
    /// creditAmountRequired, 1 mint an idempotency key in Dart,
    /// 2 use the supplied key. supplied_empty is guarded by
    /// !amount_empty (the supplied key is trimmed only then).
    rma_buy_gate(amount_empty: bool, supplied_empty: bool) {
        if supplied_empty && amount_empty { return -1; }
        if amount_empty { 0 } else if supplied_empty { 1 } else { 2 }
    }
);
plan!(
    /// watchCharge outcome: 0 return status+outcome (settled/
    /// failed/unknown), 1 return status+unknown (poll cap
    /// reached), 2 delay then loop. outcome_code is Dart's
    /// equality code (0 settled, 1 failed, 2 unknown, 3 other);
    /// cap_reached is guarded by outcome_code == 3. Other
    /// outcome codes decline.
    rma_watch_outcome(outcome_code: i64, cap_reached: bool) {
        if !(0..=3).contains(&outcome_code) { return -1; }
        if cap_reached && outcome_code != 3 { return -1; }
        if outcome_code != 3 { 0 } else if cap_reached { 1 } else { 2 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_exchange_envelope() {
        assert_eq!(rma_profile_query(true, false), 1);
        assert_eq!(rma_profile_query(true, true), 0);
        assert_eq!(rma_profile_query(false, true), -1);
        assert_eq!(rma_exchange_status(200), 1);
        assert_eq!(rma_exchange_status(404), 0);
        assert_eq!(rma_exchange_status(-1), -1);
        assert_eq!(rma_exchange_shape(0, true), 1);
        assert_eq!(rma_exchange_shape(1, false), 0);
        assert_eq!(rma_exchange_shape(2, true), -1);
        assert_eq!(rma_envelope(true, false, false), 1);
        assert_eq!(rma_envelope(false, false, true), 1);
        assert_eq!(rma_envelope(false, false, false), 0);
        assert_eq!(rma_envelope(true, true, false), -1);
    }

    #[test]
    fn call_and_ok() {
        assert_eq!(rma_call_error(false, false, false), 0);
        assert_eq!(rma_call_error(true, true, true), 1);
        assert_eq!(rma_call_error(true, true, false), 2);
        assert_eq!(rma_call_error(true, false, false), 3);
        assert_eq!(rma_call_error(false, true, false), -1);
        assert_eq!(rma_call_result(true), 1);
        assert_eq!(rma_call_result(false), 0);
        assert_eq!(rma_ok_false(true), 1);
        assert_eq!(rma_ok_false(false), 0);
        assert_eq!(rma_ok_true(true), 1);
        assert_eq!(rma_ok_true(false), 0);
    }

    #[test]
    fn key_regex_activate() {
        assert_eq!(rma_save_key(true, false, 4096), 1);
        assert_eq!(rma_save_key(true, false, 4097), 0);
        assert_eq!(rma_save_key(true, true, 0), 0);
        assert_eq!(rma_save_key(false, false, 0), 0);
        assert_eq!(rma_save_key(false, false, 5), -1);
        assert_eq!(rma_save_key(true, true, 5), -1);
        assert_eq!(rma_regex_gate(true), 1);
        assert_eq!(rma_regex_gate(false), 0);
        assert_eq!(rma_activate_result(true, true), 1);
        assert_eq!(rma_activate_result(true, false), 0);
        assert_eq!(rma_activate_result(false, true), -1);
    }

    #[test]
    fn profile_preset_buy_watch() {
        assert_eq!(rma_profile_row(false, 10, false), 2);
        assert_eq!(rma_profile_row(false, 10, true), 1);
        assert_eq!(rma_profile_row(true, 0, false), 0);
        assert_eq!(rma_profile_row(false, 129, false), 0);
        assert_eq!(rma_profile_row(true, 5, false), -1);
        assert_eq!(rma_profile_default(false, false), 1);
        assert_eq!(rma_profile_default(true, false), 0);
        assert_eq!(rma_profile_default(false, true), -1);
        assert_eq!(rma_preset_mask(true, true), 3);
        assert_eq!(rma_preset_mask(false, true), 2);
        assert_eq!(rma_buy_gate(true, false), 0);
        assert_eq!(rma_buy_gate(false, true), 1);
        assert_eq!(rma_buy_gate(false, false), 2);
        assert_eq!(rma_buy_gate(true, true), -1);
        assert_eq!(rma_watch_outcome(0, false), 0);
        assert_eq!(rma_watch_outcome(3, true), 1);
        assert_eq!(rma_watch_outcome(3, false), 2);
        assert_eq!(rma_watch_outcome(4, false), -1);
        assert_eq!(rma_watch_outcome(0, true), -1);
    }
}
