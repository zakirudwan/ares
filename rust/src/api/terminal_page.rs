//! Pure decisions from `terminal_page.dart`.
//! Only flags, codes and counts cross; labels, commands, paste text,
//! process ids, hosts and secrets stay in Dart.

/// CLI launch allowed only with no session and no chat link.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_cli_allowed(session_present: bool, chat_present: bool) -> bool {
    !session_present && !chat_present
}
/// Start CLI once when mounted and launch present.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_start_cli(mounted: bool, launch_present: bool, attempted: bool) -> bool {
    mounted && launch_present && !attempted
}
/// Tab check is stale.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_tab_stale(current: bool, contains: bool, source_present: bool, source_identical: bool, source_current: bool) -> bool {
    !current || !contains || (source_present && (!source_identical || !source_current))
}
/// Run task allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_run_allowed(busy: bool, current: bool) -> bool { !busy && current }
/// Tab limit reached.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_tab_limit(count: i64) -> bool { count >= 12 }
/// Terminal input forwarded.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_input_allowed(live: bool, feeding: bool, process_present: bool) -> bool {
    live && !feeding && !process_present
}
/// Terminal resize forwarded.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_resize_allowed(live: bool, process_present: bool) -> bool {
    live && !process_present
}
/// Remove tab allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_remove_allowed(mounted: bool, contains: bool) -> bool { mounted && contains }
/// Paste code: 0 ignore, 1 over limit, 2 review.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_paste_code(empty: bool, live: bool, process_present: bool, length: i64) -> i64 {
    if empty || !live || process_present { 0 }
    else if length > 16384 { 1 }
    else { 2 }
}
/// Insert code: 0 empty, 1 no chat, 2 insert.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_insert_code(empty: bool, chat_present: bool, chat_current: bool) -> i64 {
    if empty { 0 } else if !chat_present || !chat_current { 1 } else { 2 }
}
/// Terminal view read only.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_read_only(process_present: bool, live: bool) -> bool {
    process_present || !live
}
/// New terminal menu enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_new_enabled(busy: bool, count: i64) -> bool { !busy && count < 12 }
/// Reconnect action visible.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_reconnect_visible(live: bool, retained: bool) -> bool { !live && retained }
/// Close needs confirmation.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_close_confirm(process_present: bool, live: bool, retained: bool) -> bool {
    !process_present && (live || retained)
}
/// Monitor processes allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_monitor_allowed(chat_present: bool, owner_present: bool, chat_current: bool) -> bool {
    chat_present && owner_present && chat_current
}
/// Monitor buffer overflow.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_buffer_overflow(buffered: i64) -> bool { buffered > 131072 }
/// Ensure mirror code: 0 dismissed, 1 existing, 2 create, 3 full.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_ensure_code(dismissed: bool, mirror_present: bool, count: i64) -> i64 {
    if dismissed { 0 } else if mirror_present { 1 } else if count < 12 { 2 } else { 3 }
}
/// Disconnect code means shell expired.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_disconnect_expired(code: i64) -> bool { code == 4410 }
/// Rows for trimmed replay nudge.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_nudge_rows(rows: i64) -> i64 { if rows > 2 { rows - 1 } else { rows + 1 } }
/// Gateway start owner code: 0 no owner, 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn tp_gateway_owner(owner_present: bool, launch_present: bool, chat_present: bool, chat_current: bool) -> bool {
    owner_present && (launch_present || (chat_present && chat_current))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(tp_cli_allowed(false, false));
        assert!(!tp_cli_allowed(true, false));
        assert!(tp_start_cli(true, true, false));
        assert!(tp_tab_stale(true, true, true, false, true));
        assert!(!tp_tab_stale(true, true, false, false, false));
        assert!(tp_run_allowed(false, true));
        assert!(tp_tab_limit(12));
        assert!(tp_input_allowed(true, false, false));
        assert_eq!(tp_paste_code(false, true, false, 16385), 1);
        assert_eq!(tp_paste_code(false, true, false, 10), 2);
        assert_eq!(tp_insert_code(false, true, true), 2);
        assert!(tp_read_only(false, false));
        assert!(tp_new_enabled(false, 11));
        assert!(tp_reconnect_visible(false, true));
        assert!(tp_close_confirm(false, false, true));
        assert!(tp_monitor_allowed(true, true, true));
        assert!(tp_buffer_overflow(131073));
        assert_eq!(tp_ensure_code(false, false, 12), 3);
        assert!(tp_disconnect_expired(4410));
        assert_eq!(tp_nudge_rows(2), 3);
        assert_eq!(tp_nudge_rows(5), 4);
        assert!(tp_gateway_owner(true, false, true, true));
    }
}
