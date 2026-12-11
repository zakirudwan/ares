//! Pure decisions from `nextgen/ui/generation_speed_scope.dart`.
//! Only flags/codes/counts cross; chat/gateway/socket/session ids, profile,
//! epoch, event payloads and speed values stay Dart. Equality, identical
//! and map/type checks are computed in Dart and cross as booleans.

#[flutter_rust_bridge::frb(sync)]
pub fn nggs_rebind_code(chat_identical: bool) -> i64 {
    // didUpdateWidget rebinds only when the chat object changes.
    if chat_identical { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_owner_changed_code(
    connected_diff: bool,
    pending_diff: bool,
    socket_diff: bool,
    stored_diff: bool,
    runtime_diff: bool,
    profile_diff: bool,
    epoch_diff: bool,
) -> i64 {
    // Any owner difference rebinds (then setState only if still mounted,
    // decided in Dart after the bind).
    if connected_diff
        || pending_diff
        || socket_diff
        || stored_diff
        || runtime_diff
        || profile_diff
        || epoch_diff
    {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_connected_code(is_connected_tri: i64) -> i64 {
    // socket?.isConnected ?? false: -1 null socket, 0 false, 1 true.
    if is_connected_tri == 1 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_bind_proceed_code(pending: bool) -> i64 {
    // A pending connection mutation captures state then returns before
    // subscribing or calling session.stats.
    if pending { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_generation_code(generation: i64) -> i64 {
    // ++_generation on bind and on dispose; identity, no clamp/wrap logic
    // beyond the increment itself.
    generation + 1
}
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_current_code(
    mounted: bool,
    generation: i64,
    current_generation: i64,
    chat_identical: bool,
    stored_same: bool,
    runtime_same: bool,
    profile_same: bool,
    socket_identical: bool,
    epoch_current: bool,
) -> i64 {
    if mounted
        && generation == current_generation
        && chat_identical
        && stored_same
        && runtime_same
        && profile_same
        && socket_identical
        && epoch_current
    {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_accept_queue_code(
    current: bool,
    live_ready: bool,
    has_live: bool,
    pending_len: i64,
) -> i64 {
    // 0 not current: drop entirely. 1 current, no queue. 2 queue.
    // 3 evict oldest (exactly at cap 64) then queue. Above cap cannot
    // happen through this path; it keeps queueing without evicting,
    // matching the original == 64 check.
    if !current {
        0
    } else if live_ready || !has_live {
        1
    } else if pending_len == 64 {
        3
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_allow_live_code(live_ready: bool, connected: bool) -> i64 {
    if live_ready && connected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_tracker_set_state_code(accepted: bool) -> i64 {
    if accepted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_event_proceed_code(
    current: bool,
    session_id_is_null: bool,
    mapped_is_null: bool,
    mapped_same_as_stored: bool,
    sid_same_as_runtime: bool,
) -> i64 {
    // Original: drop when not current or no session id; drop when a mapped
    // stored id exists and differs; drop when sid is not the runtime id
    // and the mapping does not prove it is the stored session.
    if !current || session_id_is_null {
        return 0;
    }
    if !mapped_is_null && !mapped_same_as_stored {
        return 0;
    }
    if !sid_same_as_runtime && (mapped_is_null || !mapped_same_as_stored) {
        return 0;
    }
    1
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_event_type_code(is_usage: bool, is_complete: bool, is_info: bool) -> i64 {
    if is_usage || is_complete || is_info { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_usage_source_code(usage_is_map: bool) -> i64 {
    // 1 usage['generation_speed'], 0 event.data['generation_speed'].
    if usage_is_map { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_capabilities_source_code(params_is_map: bool, payload_is_map: bool) -> i64 {
    // payload only exists when params is a Map; capabilities is the payload
    // Map when present, otherwise the ready frame itself.
    if params_is_map && payload_is_map { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_stats_call_code(
    target_is_null: bool,
    stats_capability: bool,
    current: bool,
) -> i64 {
    // One session.stats read per binding, only with a runtime target, the
    // generation_speed_stats capability, and a still-current binding.
    if !target_is_null && stats_capability && current {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_live_param_code(live_capability: bool) -> i64 {
    // generation_live param is included only when the capability is true.
    if live_capability { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nggs_stats_result_code(current: bool, live_capability: bool, has_live: bool) -> i64 {
    // 0 not current: drop. 1 accept only. 2 accept then replay pending live
    // observations (liveReady became true).
    if !current {
        0
    } else if live_capability && has_live {
        2
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn generation_speed_scope_match_dart() {
        assert_eq!(nggs_rebind_code(true), 0);
        assert_eq!(nggs_rebind_code(false), 1);
        assert_eq!(
            nggs_owner_changed_code(false, false, false, false, false, false, false),
            0
        );
        assert_eq!(
            nggs_owner_changed_code(false, false, false, false, false, false, true),
            1
        );
        assert_eq!(
            nggs_owner_changed_code(true, false, false, false, false, false, false),
            1
        );
        assert_eq!(nggs_connected_code(-1), 0);
        assert_eq!(nggs_connected_code(0), 0);
        assert_eq!(nggs_connected_code(1), 1);
        assert_eq!(nggs_bind_proceed_code(true), 0);
        assert_eq!(nggs_bind_proceed_code(false), 1);
        assert_eq!(nggs_generation_code(0), 1);
        assert_eq!(nggs_generation_code(41), 42);
        assert_eq!(
            nggs_current_code(true, 3, 3, true, true, true, true, true, true),
            1
        );
        assert_eq!(
            nggs_current_code(true, 3, 4, true, true, true, true, true, true),
            0
        );
        assert_eq!(
            nggs_current_code(false, 3, 3, true, true, true, true, true, true),
            0
        );
        assert_eq!(
            nggs_current_code(true, 3, 3, true, true, true, true, true, false),
            0
        );
        assert_eq!(nggs_accept_queue_code(false, false, true, 0), 0);
        assert_eq!(nggs_accept_queue_code(true, true, true, 0), 1);
        assert_eq!(nggs_accept_queue_code(true, false, false, 0), 1);
        assert_eq!(nggs_accept_queue_code(true, false, true, 63), 2);
        assert_eq!(nggs_accept_queue_code(true, false, true, 64), 3);
        assert_eq!(nggs_accept_queue_code(true, false, true, 65), 2);
        assert_eq!(nggs_allow_live_code(true, true), 1);
        assert_eq!(nggs_allow_live_code(true, false), 0);
        assert_eq!(nggs_allow_live_code(false, true), 0);
        assert_eq!(nggs_tracker_set_state_code(true), 1);
        assert_eq!(nggs_tracker_set_state_code(false), 0);
        // Event filter: runtime sid, no mapping.
        assert_eq!(nggs_event_proceed_code(true, false, true, false, true), 1);
        // Mapped to stored, sid not runtime: proceed.
        assert_eq!(nggs_event_proceed_code(true, false, false, true, false), 1);
        // Mapped elsewhere: drop even if sid is runtime.
        assert_eq!(nggs_event_proceed_code(true, false, false, false, true), 0);
        // No mapping and sid not runtime: drop.
        assert_eq!(nggs_event_proceed_code(true, false, true, false, false), 0);
        assert_eq!(nggs_event_proceed_code(false, false, true, false, true), 0);
        assert_eq!(nggs_event_proceed_code(true, true, true, false, true), 0);
        assert_eq!(nggs_event_type_code(true, false, false), 1);
        assert_eq!(nggs_event_type_code(false, true, false), 1);
        assert_eq!(nggs_event_type_code(false, false, true), 1);
        assert_eq!(nggs_event_type_code(false, false, false), 0);
        assert_eq!(nggs_usage_source_code(true), 1);
        assert_eq!(nggs_usage_source_code(false), 0);
        assert_eq!(nggs_capabilities_source_code(true, true), 1);
        assert_eq!(nggs_capabilities_source_code(true, false), 0);
        assert_eq!(nggs_capabilities_source_code(false, true), 0);
        assert_eq!(nggs_capabilities_source_code(false, false), 0);
        assert_eq!(nggs_stats_call_code(false, true, true), 1);
        assert_eq!(nggs_stats_call_code(true, true, true), 0);
        assert_eq!(nggs_stats_call_code(false, false, true), 0);
        assert_eq!(nggs_stats_call_code(false, true, false), 0);
        assert_eq!(nggs_live_param_code(true), 1);
        assert_eq!(nggs_live_param_code(false), 0);
        assert_eq!(nggs_stats_result_code(false, true, true), 0);
        assert_eq!(nggs_stats_result_code(true, true, true), 2);
        assert_eq!(nggs_stats_result_code(true, true, false), 1);
        assert_eq!(nggs_stats_result_code(true, false, true), 1);
    }
}
