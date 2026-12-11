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


/// Session-missing plan over Dart-computed equality flags: 1 missing,
/// 0 not missing, -1 decline on impossible flag combinations so the
/// caller falls back to the original expression. A body id that is
/// present and different wins first; then a map reason checks its own
/// id before its code; a non-map reason uses the string-code flag.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn da_session_missing_plan(body_id_present: bool, body_id_eq: bool, reason_is_map: bool, reason_id_present: bool, reason_id_eq: bool, reason_code_eq: bool, reason_string_code_eq: bool) -> i64 {
    if (reason_is_map && reason_string_code_eq)
        || (body_id_eq && !body_id_present)
        || (reason_id_eq && !reason_id_present)
        || (reason_code_eq && !reason_is_map)
    {
        return -1;
    }
    if body_id_present && !body_id_eq {
        0
    } else if reason_is_map {
        if reason_id_present && !reason_id_eq {
            0
        } else if reason_code_eq {
            1
        } else {
            0
        }
    } else if reason_string_code_eq {
        1
    } else {
        0
    }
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

    #[test]
    fn session_missing_plan_brute_force() {
        for flags in 0..128u32 {
            let body_present = flags & 1 != 0;
            let body_eq = flags & 2 != 0;
            let is_map = flags & 4 != 0;
            let reason_present = flags & 8 != 0;
            let reason_eq = flags & 16 != 0;
            let code_eq = flags & 32 != 0;
            let string_eq = flags & 64 != 0;
            let got = da_session_missing_plan(body_present, body_eq, is_map, reason_present, reason_eq, code_eq, string_eq);
            let decline = (is_map && string_eq)
                || (body_eq && !body_present)
                || (reason_eq && !reason_present)
                || (code_eq && !is_map);
            if decline {
                assert_eq!(got, -1, "flags={flags}");
                continue;
            }
            let want = if body_present && !body_eq {
                0
            } else if is_map {
                if reason_present && !reason_eq { 0 } else if code_eq { 1 } else { 0 }
            } else if string_eq {
                1
            } else {
                0
            };
            assert_eq!(got, want, "flags={flags}");
        }
    }
}
