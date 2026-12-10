//! Pure plan/status decisions from `kanban_dashboard_transport.dart`.
//! Only flags, codes and counts cross; ids, slugs, names, bodies, paths,
//! tickets and secrets stay in Dart (regex/equality computed there).

/// Optional board route: 0 absent (null/empty), 1 valid, 2 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_board_code(absent: bool, regex_match: bool) -> i64 {
    if absent { 0 } else if regex_match { 1 } else { 2 }
}
/// Required task id validity (regex in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_task_valid(regex_match: bool) -> bool { regex_match }
/// Profile route: 0 valid, 1 invalid (reserved name or regex miss).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_profile_code(is_current: bool, regex_match: bool) -> i64 {
    if is_current || !regex_match { 1 } else { 0 }
}
/// Effective profile is the default when named profile absent/empty.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_profile_default(absent: bool) -> bool { absent }
/// Route shape valid: plugins/kanban prefix, at least 3 segments, no bad
/// segment (per-segment scan in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_route_valid(count: i64, first_plugins: bool, second_kanban: bool, any_bad: bool) -> bool {
    count >= 3 && first_plugins && second_kanban && !any_bad
}
/// Segment bad: empty, dot, dotdot, or forbidden char (flags from Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_segment_bad(empty: bool, dot: bool, dotdot: bool, forbidden: bool) -> bool {
    empty || dot || dotdot || forbidden
}
/// Response byte cap: 2 MiB on 200, else 16 KiB.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_max_bytes(status: i64) -> i64 {
    if status == 200 { 2 * 1024 * 1024 } else { 16 * 1024 }
}
/// Chunk action: 0 add, 1 too-large throw (200 overflow), 2 drop chunk.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_chunk_action(current: i64, chunk: i64, max_bytes: i64, status: i64) -> i64 {
    if current + chunk <= max_bytes { 0 } else if status == 200 { 1 } else { 2 }
}
/// Exchange status route: 0 decode, 1 refused (400/409),
/// 2 board-not-found, 3 generic HTTP error.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_status_route(status: i64, board_scoped: bool, board_default: bool, detail_has_board: bool) -> i64 {
    if status == 200 { 0 }
    else if status == 400 || status == 409 { 1 }
    else if status == 404 && board_scoped && !board_default && detail_has_board { 2 }
    else { 3 }
}
/// Attachment invalid: bad leaf or empty/oversize bytes.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_attachment_invalid(leaf_empty: bool, leaf_dot: bool, leaf_dotdot: bool, bytes_len: i64) -> bool {
    leaf_empty || leaf_dot || leaf_dotdot || bytes_len <= 0 || bytes_len > 25 * 1024 * 1024
}
/// Upload receipt chunk would exceed 64 KiB.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_receipt_too_large(current: i64, chunk: i64) -> bool {
    current + chunk > 64 * 1024
}
/// Upload status route: 0 refused (400/409/413), 1 HTTP error, 2 decode.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_upload_route(status: i64) -> i64 {
    if status == 400 || status == 409 || status == 413 { 0 }
    else if status != 200 { 1 } else { 2 }
}
/// Socket origin safe: https, or http on loopback host (flags from Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_origin_safe(is_https: bool, is_http: bool, loopback_host: bool) -> bool {
    is_https || (is_http && loopback_host)
}
/// Ticket shape validity (regex in Dart; ticket itself never crosses).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_ticket_valid(regex_match: bool) -> bool { regex_match }
/// Include since query only when present and non-negative.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_include_since(present: bool, since: i64) -> bool { present && since >= 0 }
/// Error detail truncate threshold exceeded (240 chars).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_detail_truncate(len: i64) -> bool { len > 240 }
/// Board create invalid: slug absent, name empty or over 120.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_board_create_invalid(slug_absent: bool, name_len: i64) -> bool {
    slug_absent || name_len <= 0 || name_len > 120
}
/// Archive invalid: slug absent or default board.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_archive_invalid(slug_absent: bool, is_default: bool) -> bool {
    slug_absent || is_default
}
/// Import archive invalid: empty after trim or control chars present.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_import_invalid(empty: bool, has_control: bool) -> bool { empty || has_control }
/// Log tail clamp 512..65536.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_tail_clamp(tail: i64) -> i64 { tail.clamp(512, 65536) }
/// Task title invalid: empty or over 400.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_title_invalid(len: i64) -> bool { len <= 0 || len > 400 }
/// Workspace kind allowed code from Dart: 0 absent, 1 allowed, 2 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_workspace_code(present: bool, allowed: bool) -> i64 {
    if !present { 0 } else if allowed { 1 } else { 2 }
}
/// Include goal max turns only when positive.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_include_goal_turns(present: bool, turns: i64) -> bool { present && turns > 0 }
/// Bulk selection invalid: empty or over 200 ids.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_bulk_invalid(count: i64) -> bool { count <= 0 || count > 200 }
/// Required trimmed text empty (comment/draft title).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_text_empty(len: i64) -> bool { len <= 0 }
/// Self-link: parent equals child (equality in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_self_link(equal: bool) -> bool { equal }
/// Optional field include: present and non-empty after trim flag.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_include_optional(present: bool, non_empty: bool) -> bool { present && non_empty }
/// Optional list include: present and non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn kdt_include_list(present: bool, count: i64) -> bool { present && count > 0 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert_eq!(kdt_board_code(true, false), 0);
        assert_eq!(kdt_board_code(false, false), 2);
        assert_eq!(kdt_profile_code(true, true), 1);
        assert!(kdt_route_valid(3, true, true, false));
        assert!(!kdt_route_valid(2, true, true, false));
        assert_eq!(kdt_max_bytes(200), 2097152);
        assert_eq!(kdt_chunk_action(10, 5, 12, 200), 1);
        assert_eq!(kdt_chunk_action(10, 5, 12, 500), 2);
        assert_eq!(kdt_status_route(404, true, false, true), 2);
        assert_eq!(kdt_status_route(404, true, true, true), 3);
        assert_eq!(kdt_upload_route(413), 0);
        assert!(kdt_origin_safe(false, true, true));
        assert!(!kdt_origin_safe(false, true, false));
        assert_eq!(kdt_tail_clamp(1), 512);
        assert_eq!(kdt_tail_clamp(999999), 65536);
        assert!(kdt_bulk_invalid(201));
        assert!(kdt_attachment_invalid(false, false, false, 0));
    }
}
