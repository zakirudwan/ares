//! Pure status/plan decisions from `dashboard_api_client.dart`. Only
//! flags, codes and counts cross; ids, bodies, messages stay in Dart.

/// 2xx success.
#[flutter_rust_bridge::frb(sync)]
pub fn da_ok(status: i64) -> bool {
    (200..300).contains(&status)
}
/// Exactly 200.
#[flutter_rust_bridge::frb(sync)]
pub fn da_is_200(status: i64) -> bool {
    status == 200
}
/// Exactly 404.
#[flutter_rust_bridge::frb(sync)]
pub fn da_is_404(status: i64) -> bool {
    status == 404
}
/// Identity snapshot route: 0 no-identity (old gateway), 1 not-found,
/// 2 proceed, 3 request-error. Message shape flags computed in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn da_identity_code(status: i64, is_json: bool, msg_not_found: bool, msg_no_endpoint: bool) -> i64 {
    if status == 404 {
        if !is_json || msg_not_found || msg_no_endpoint { 0 } else { 1 }
    } else if !is_json {
        0
    } else if da_ok(status) {
        2
    } else {
        3
    }
}
/// Lost race: 409 plus conflict marker flag (body scan in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn da_lost_race(status: i64, has_marker: bool) -> bool {
    status == 409 && has_marker
}
/// Patch attempts: title writes are not retried.
#[flutter_rust_bridge::frb(sync)]
pub fn da_patch_attempts(has_title: bool) -> i64 {
    if has_title { 1 } else { 2 }
}
/// Retry after lost race only with identity.
#[flutter_rust_bridge::frb(sync)]
pub fn da_retry_race(has_identity: bool, lost_race: bool) -> bool {
    has_identity && lost_race
}
/// Error message source code: 0 detail string, 1 inner string, 2 HTTP.
#[flutter_rust_bridge::frb(sync)]
pub fn da_error_source(detail_string: bool, detail_map: bool, inner_string: bool) -> i64 {
    if detail_string {
        0
    } else if detail_map && inner_string {
        1
    } else {
        2
    }
}
/// Decode map route: 0 empty, 1 map, 2 wrap as data.
#[flutter_rust_bridge::frb(sync)]
pub fn da_decode_code(body_empty: bool, is_map: bool) -> i64 {
    if body_empty {
        0
    } else if is_map {
        1
    } else {
        2
    }
}
/// Revision value: int passes, else 0. Generation: int passes else none
/// encoded by caller flag; here value or -1 sentinel for non-int.
#[flutter_rust_bridge::frb(sync)]
pub fn da_revision(is_int: bool, value: i64) -> i64 {
    if is_int { value } else { 0 }
}
/// Limit clamp 0..500.
#[flutter_rust_bridge::frb(sync)]
pub fn da_limit_clamp(limit: i64) -> i64 {
    limit.clamp(0, 500)
}
/// Include offset query only when non-zero.
#[flutter_rust_bridge::frb(sync)]
pub fn da_include_offset(offset: i64) -> bool {
    offset != 0
}
/// Order latest when requested or no limit.
#[flutter_rust_bridge::frb(sync)]
pub fn da_order_latest(latest: bool, has_limit: bool) -> bool {
    latest || !has_limit
}
/// Confirmed field mismatch flag.
#[flutter_rust_bridge::frb(sync)]
pub fn da_confirmed_mismatch(has_key: bool, equal: bool) -> bool {
    has_key && !equal
}
/// Session missing check route: 404 plus marker.
#[flutter_rust_bridge::frb(sync)]
pub fn da_session_missing(status: i64, marker: bool) -> bool {
    status == 404 && marker
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn status_codes() {
        assert!(da_ok(204));
        assert!(!da_ok(300));
        assert_eq!(da_identity_code(404, false, false, false), 0);
        assert_eq!(da_identity_code(404, true, false, false), 1);
        assert_eq!(da_identity_code(500, true, false, false), 3);
        assert_eq!(da_identity_code(200, false, false, false), 0);
        assert!(da_lost_race(409, true));
        assert_eq!(da_patch_attempts(true), 1);
        assert_eq!(da_limit_clamp(999), 500);
    }
}
