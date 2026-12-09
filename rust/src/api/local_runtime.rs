//! Pure decisions from `local_runtime_platform.dart`. Only flags, codes and
//! counts cross the bridge; tokens, ids, names, paths and content stay in Dart.

/// Effective download bytes prefer a positive total.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_effective_download_bytes(total: i64, expected: i64) -> i64 {
    if total > 0 { total } else { expected }
}

/// Available models: 0 none, 1 list, 2 single.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_available_models_code(count: i64, has_model: bool) -> i64 {
    if count > 0 { 1 } else if has_model { 2 } else { 0 }
}

/// Tri-state code 2 is false; everything else defaults true.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_default_true(code: i64) -> bool {
    code != 2
}

/// Tri-state code 1 is true; everything else defaults false.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_default_false(code: i64) -> bool {
    code == 1
}

/// Enabled falls back only when the first value is null.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_enabled_fallback(enabled: i64, background: i64) -> bool {
    if enabled != 0 { enabled == 1 } else { background == 1 }
}

/// Numeric field or its default.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_num_or_default(present: bool, value: i64, default_value: i64) -> i64 {
    if present { value } else { default_value }
}

/// Model shape bits: 1 map, 2 list.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_model_shape_code(is_map: bool, is_list: bool) -> i64 {
    (is_map as i64) | ((is_list as i64) << 1)
}

/// Downloading includes verifying.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_is_downloading(downloading: bool, verifying: bool) -> bool {
    downloading || verifying
}

/// Paused state flag.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_is_paused(paused: bool) -> bool {
    paused
}

/// Starting state flag.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_is_starting(starting: bool) -> bool {
    starting
}

/// Stopping state flag.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_is_stopping(stopping: bool) -> bool {
    stopping
}

/// Download fraction, -1 when total is not positive.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_download_fraction(downloaded: i64, total: i64) -> f64 {
    if total <= 0 { -1.0 } else { (downloaded as f64 / total as f64).clamp(0.0, 1.0) }
}

/// Profile override: 0 none, 1 false, 2 true.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_profile_override_code(is_bool: bool, value: bool) -> i64 {
    if !is_bool { 0 } else if value { 2 } else { 1 }
}

/// Build gate.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_build_disabled(build_enabled: bool) -> bool {
    !build_enabled
}

/// Missing platform reply.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_raw_missing(raw_present: bool) -> bool {
    !raw_present
}

/// Reply ok only when exactly true.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_ok_reply(ok_code: i64) -> bool {
    ok_code == 1
}

/// Health probe needs a port and a token flag.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_health_precheck(port: i64, token_nonempty: bool) -> bool {
    port > 0 && token_nonempty
}

/// Health readiness; false runtime-ready blocks.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_health_ready(status_code: i64, is_map: bool, status_ok: bool, runtime_code: i64, model_code: i64) -> bool {
    status_code == 200 && is_map && status_ok && (runtime_code == 1 || (runtime_code == 0 && model_code == 1))
}

/// Running needs a live port.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_is_running(running: bool, live_port: i64) -> bool {
    running && live_port > 0
}

/// Live endpoint gate before equality checks.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_matches_gate(is_local: bool, running: bool, token_nonempty: bool) -> bool {
    is_local && running && token_nonempty
}

/// Live endpoint equality flags.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_matches_equal(port_equal: bool, token_equal: bool) -> bool {
    port_equal && token_equal
}

/// Live refresh entry: 0 refuse, 1 refresh, 2 status.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_live_entry_code(is_local: bool, initialized: bool) -> i64 {
    if !is_local { 0 } else if !initialized { 1 } else { 2 }
}

/// Live endpoint ready flags.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_live_ready(running: bool, token_nonempty: bool) -> bool {
    running && token_nonempty
}

/// Verify entry: 0 refuse, 1 refresh, 2 status.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_verify_entry_code(is_local: bool, token_nonempty: bool, initialized: bool) -> i64 {
    if !is_local || !token_nonempty { 0 } else if !initialized { 1 } else { 2 }
}

/// Verify result after the probe.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_verify_final(healthy: bool, generation_equal: bool, matches: bool) -> bool {
    healthy && generation_equal && matches
}

/// Refresh branch: 0 unsupported, 1 clear live, 2 keep.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_refresh_branch(supported: bool, status_running: bool) -> i64 {
    if !supported { 0 } else if !status_running { 1 } else { 2 }
}

/// Status event: 0 stale, 1 accept and clear, 2 accept.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_status_event_code(next_generation: i64, native_generation: i64, next_running: bool) -> i64 {
    if next_generation < native_generation { 0 } else if !next_running { 1 } else { 2 }
}

/// Model switch blocked while busy.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_select_blocked(has_start: bool, running: bool, downloading: bool) -> bool {
    has_start || running || downloading
}

/// Unsupported gate.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_unsupported(supported: bool) -> bool {
    !supported
}

/// Existing start is current.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_existing_current(has_existing: bool, generation_equal: bool) -> bool {
    has_existing && generation_equal
}

/// Generation fencing mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_generation_mismatch(snapshot: i64, current: i64) -> bool {
    snapshot != current
}

/// Initialization still needed.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_needs_init(initialized: bool) -> bool {
    !initialized
}

/// Start result invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_perform_invalid(ok: bool, port: i64, token_nonempty: bool) -> bool {
    !ok || port <= 0 || !token_nonempty
}

/// Native generation advances.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_native_advance(result_generation: i64, native_generation: i64) -> bool {
    result_generation > native_generation
}

/// Probe only when running with a token flag.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_ensure_probe_needed(running: bool, token_present: bool) -> bool {
    running && token_present
}

/// Ensure start invalid; empty token is not checked here.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_ensure_invalid(ok: bool, token_present: bool, port: i64) -> bool {
    !ok || !token_present || port <= 0
}

/// Binding ownership without the Dart callback.
#[flutter_rust_bridge::frb(sync)]
pub fn lr_owns_partial(generation_equal: bool, running: bool, port_equal: bool, token_equal: bool) -> bool {
    generation_equal && running && port_equal && token_equal
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flags_and_codes() {
        assert_eq!(lr_effective_download_bytes(0, 7), 7);
        assert_eq!(lr_available_models_code(0, true), 2);
        assert!(lr_default_true(3));
        assert!(!lr_default_false(3));
        assert!(!lr_enabled_fallback(2, 1));
        assert!(lr_enabled_fallback(0, 1));
        assert_eq!(lr_num_or_default(false, 1, 9), 9);
        assert_eq!(lr_model_shape_code(true, true), 3);
        assert!(lr_is_downloading(false, true));
        assert_eq!(lr_download_fraction(1, 0), -1.0);
        assert_eq!(lr_profile_override_code(true, false), 1);
        assert!(lr_build_disabled(false));
        assert!(lr_health_ready(200, true, true, 0, 1));
        assert!(!lr_health_ready(200, true, true, 2, 1));
        assert_eq!(lr_status_event_code(1, 2, true), 0);
        assert!(lr_perform_invalid(true, 1, false));
        assert!(!lr_ensure_invalid(true, true, 1));
    }
}
