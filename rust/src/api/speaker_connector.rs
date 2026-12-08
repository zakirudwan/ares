//! Direct-voice speaker and connector-push decisions.
//! Dart keeps players, channels, HTTP, objects, secrets (presence booleans
//! only cross) and originals as fallback.
//! Speech outcome indices: 0 completed, 1 canceled, 2 unavailable,
//! 3 failed, 4 deadline (Dart enum order).

/// Sink play gate: 1 canceled when disposed, -1 proceed to play.
#[flutter_rust_bridge::frb(sync)]
pub fn sink_play_code(disposed: bool) -> i32 {
    if disposed { 1 } else { -1 }
}

/// Player-complete listener completes only an unfinished completer.
#[flutter_rust_bridge::frb(sync)]
pub fn sink_complete_code(is_completed: bool) -> i32 {
    i32::from(!is_completed)
}

/// Sink stop completes an unfinished active playback as canceled.
#[flutter_rust_bridge::frb(sync)]
pub fn sink_stop_code(has_active: bool, is_completed: bool) -> i32 {
    i32::from(has_active && !is_completed)
}

/// Sink dispose proceeds only once.
#[flutter_rust_bridge::frb(sync)]
pub fn sink_dispose_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Speaker route: 0 fallback (no direct voice), 1 fallback (no/empty
/// bytes), 2 canceled (stale), 3 play direct bytes. is_current is only
/// consulted after usable bytes, exactly like Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn speaker_route_code(
    has_voice: bool,
    has_bytes: bool,
    bytes_empty: bool,
    is_current: bool,
) -> i32 {
    if !has_voice {
        return 0;
    }
    if !has_bytes || bytes_empty {
        return 1;
    }
    if !is_current {
        return 2;
    }
    3
}

/// An injected sink belongs to its injector; only an owned sink disposes.
#[flutter_rust_bridge::frb(sync)]
pub fn speaker_owned_code(has_injected: bool) -> i32 {
    i32::from(!has_injected)
}

/// Endpoint is usable only with endpoint + p256dh + auth present.
#[flutter_rust_bridge::frb(sync)]
pub fn push_has_endpoint_code(endpoint: bool, p256dh: bool, auth: bool) -> i32 {
    i32::from(endpoint && p256dh && auth)
}

/// Server push delivers replies only for the paired connection.
#[flutter_rust_bridge::frb(sync)]
pub fn push_delivers_code(paired: bool, same_connection: bool) -> i32 {
    i32::from(paired && same_connection)
}

/// State equality from per-field equality flags; ragged input declines.
#[flutter_rust_bridge::frb(sync)]
pub fn push_state_equal_code(field_eq: Vec<bool>) -> i32 {
    if field_eq.len() != 11 {
        return -1;
    }
    i32::from(field_eq.iter().all(|eq| *eq))
}

/// initialize(): 0 not Android, 1 register listener then refresh/drain,
/// 2 refresh/drain only. platform: TargetPlatform.index (android = 0).
#[flutter_rust_bridge::frb(sync)]
pub fn push_init_code(platform: i32, initialized: bool) -> i32 {
    if platform != 0 {
        return 0;
    }
    if initialized { 2 } else { 1 }
}

/// Native call is the change notification.
#[flutter_rust_bridge::frb(sync)]
pub fn push_changed_code(is_changed: bool) -> i32 {
    i32::from(is_changed)
}

/// A drained tap routes only when present and non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn push_tap_code(has_tap: bool, tap_empty: bool) -> i32 {
    i32::from(has_tap && !tap_empty)
}

/// HTTP outcome: 0 ok (2xx), 1 relay missing (404 relay), 2 connector
/// missing (404 other), 3 error detail.
#[flutter_rust_bridge::frb(sync)]
pub fn push_http_code(status: i32, is_relay: bool) -> i32 {
    if status == 404 {
        return if is_relay { 1 } else { 2 };
    }
    if (200..300).contains(&status) { 0 } else { 3 }
}

/// Relay gate: 0 ok, 1 not running, 2 keys missing.
#[flutter_rust_bridge::frb(sync)]
pub fn push_relay_code(running: bool, has_vapid: bool, has_relay_url: bool) -> i32 {
    if !running {
        return 1;
    }
    if !has_vapid || !has_relay_url {
        return 2;
    }
    0
}

/// Register PlatformException code: 0 no distributor, 1 choice needed,
/// 2 other (message/code passthrough stays Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn push_register_error_code(code: String) -> i32 {
    match code.as_str() {
        "push_transport_unavailable" => 0,
        "push_transport_choice" => 1,
        _ => 2,
    }
}

/// Endpoint poll: 0 done, 1 throw last error, 2 timeout, 3 wait.
/// Error wins over deadline, exactly like Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn push_poll_code(
    has_endpoint: bool,
    has_error: bool,
    registering: bool,
    past_deadline: bool,
) -> i32 {
    if has_endpoint {
        return 0;
    }
    if has_error && !registering {
        return 1;
    }
    if past_deadline {
        return 2;
    }
    3
}

/// Pairing reply must carry install id + preview key (presence only).
#[flutter_rust_bridge::frb(sync)]
pub fn push_pairing_code(has_install: bool, has_preview: bool) -> i32 {
    i32::from(has_install && has_preview)
}

/// Unpair deletes the relay device only with dashboard + device id.
#[flutter_rust_bridge::frb(sync)]
pub fn push_unpair_code(has_dashboard: bool, has_device: bool) -> i32 {
    i32::from(has_dashboard && has_device)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn speaker_decisions() {
        assert_eq!(sink_play_code(true), 1);
        assert_eq!(sink_play_code(false), -1);
        assert_eq!(sink_complete_code(false), 1);
        assert_eq!(sink_complete_code(true), 0);
        assert_eq!(sink_stop_code(true, false), 1);
        assert_eq!(sink_stop_code(true, true), 0);
        assert_eq!(sink_stop_code(false, false), 0);
        assert_eq!(sink_dispose_code(false), 1);
        assert_eq!(sink_dispose_code(true), 0);
        assert_eq!(speaker_route_code(false, false, false, false), 0);
        assert_eq!(speaker_route_code(true, false, false, true), 1);
        assert_eq!(speaker_route_code(true, true, true, true), 1);
        assert_eq!(speaker_route_code(true, true, false, false), 2);
        assert_eq!(speaker_route_code(true, true, false, true), 3);
        assert_eq!(speaker_owned_code(false), 1);
        assert_eq!(speaker_owned_code(true), 0);
    }

    #[test]
    fn connector_decisions() {
        assert_eq!(push_has_endpoint_code(true, true, true), 1);
        assert_eq!(push_has_endpoint_code(true, true, false), 0);
        assert_eq!(push_delivers_code(true, true), 1);
        assert_eq!(push_delivers_code(true, false), 0);
        assert_eq!(push_state_equal_code(vec![true; 11]), 1);
        assert_eq!(push_state_equal_code(vec![true; 10]), -1);
        let mut fields = vec![true; 11];
        fields[4] = false;
        assert_eq!(push_state_equal_code(fields), 0);
        assert_eq!(push_init_code(1, false), 0);
        assert_eq!(push_init_code(0, false), 1);
        assert_eq!(push_init_code(0, true), 2);
        assert_eq!(push_changed_code(true), 1);
        assert_eq!(push_tap_code(true, false), 1);
        assert_eq!(push_tap_code(true, true), 0);
        assert_eq!(push_tap_code(false, false), 0);
        assert_eq!(push_http_code(200, true), 0);
        assert_eq!(push_http_code(299, false), 0);
        assert_eq!(push_http_code(404, true), 1);
        assert_eq!(push_http_code(404, false), 2);
        assert_eq!(push_http_code(500, true), 3);
        assert_eq!(push_http_code(199, false), 3);
        assert_eq!(push_relay_code(false, false, false), 1);
        assert_eq!(push_relay_code(true, false, true), 2);
        assert_eq!(push_relay_code(true, true, true), 0);
        assert_eq!(
            push_register_error_code("push_transport_unavailable".into()),
            0
        );
        assert_eq!(push_register_error_code("push_transport_choice".into()), 1);
        assert_eq!(push_register_error_code("other".into()), 2);
        assert_eq!(push_poll_code(true, true, false, true), 0);
        assert_eq!(push_poll_code(false, true, false, true), 1);
        assert_eq!(push_poll_code(false, true, true, true), 2);
        assert_eq!(push_poll_code(false, false, false, false), 3);
        assert_eq!(push_pairing_code(true, true), 1);
        assert_eq!(push_pairing_code(true, false), 0);
        assert_eq!(push_unpair_code(true, true), 1);
        assert_eq!(push_unpair_code(false, true), 0);
    }
}
