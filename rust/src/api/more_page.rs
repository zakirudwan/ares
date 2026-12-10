//! Pure decisions from `more_page.dart`. Only flags, codes and counts
//! cross; urls, ids, titles, config text and errors stay in Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mor_cli_code(can_open: bool) -> i64 {
    if can_open {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_socket_rpc(present: bool, connected: bool) -> bool {
    present && connected
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_open_session_gate(mounted: bool, same_gateway: bool) -> bool {
    mounted && same_gateway
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_dashboard_code(has_launcher: bool, uri_valid: bool) -> i64 {
    if has_launcher {
        1
    } else if uri_valid {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_dashboard_toast(launched: bool, mounted: bool) -> bool {
    !launched && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_archived_code(has_error: bool, loaded: bool, empty: bool) -> i64 {
    if has_error {
        1
    } else if !loaded {
        2
    } else if empty {
        3
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_mounted_code(mounted: bool) -> i64 {
    if mounted {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_max_pages() -> i64 {
    5
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_query_code(has_profile: bool) -> i64 {
    if has_profile {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_status_ok(code: i64) -> bool {
    code == 200
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_status_success(code: i64) -> bool {
    (200..300).contains(&code)
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_config_code(loading: bool, has_error: bool) -> i64 {
    if loading {
        1
    } else if has_error {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_save_enabled(loading: bool, saving: bool, has_error: bool) -> bool {
    !loading && !saving && !has_error
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_save_label_code(saving: bool) -> i64 {
    if saving {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mor_path_shown(has_path: bool) -> bool {
    has_path
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn precedence() {
        assert_eq!(mor_archived_code(true, false, true), 1);
        assert_eq!(mor_archived_code(false, false, true), 2);
        assert_eq!(mor_archived_code(false, true, true), 3);
        assert_eq!(mor_archived_code(false, true, false), 0);
        assert!(mor_status_success(204));
        assert!(!mor_status_success(300));
        assert!(!mor_save_enabled(false, true, false));
        assert!(mor_save_enabled(false, false, false));
        assert_eq!(mor_dashboard_code(true, false), 1);
        assert_eq!(mor_config_code(true, true), 1);
    }
}
