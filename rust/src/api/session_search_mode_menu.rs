//! Session search mode menu decisions from
//! `lib/core/widgets/session_search_mode_menu.dart`.
//!
//! Widget tree, l10n text, icons, item values/order and every side
//! effect stay Dart; only the server-mode and mounted flags cross.
//! There is deliberately no onSelected guard: re-selecting the active
//! mode still calls `setServer`, exactly as Dart. The checked code is
//! computed inside the lazy `itemBuilder` closure in Dart, never
//! hoisted to build time.

/// Tooltip label: 1 = gateway label, 0 = on-device label.
#[flutter_rust_bridge::frb(sync)]
pub fn ssmm_tooltip_code(server_enabled: bool) -> i64 {
    if server_enabled { 1 } else { 0 }
}

/// Menu icon: 1 = manage_search, 0 = phone_android.
#[flutter_rust_bridge::frb(sync)]
pub fn ssmm_icon_code(server_enabled: bool) -> i64 {
    if server_enabled { 1 } else { 0 }
}

/// Checked item: 1 = gateway item checked, 0 = local item checked.
/// Exact complements; precisely one item is checked.
#[flutter_rust_bridge::frb(sync)]
pub fn ssmm_checked_item_code(server_enabled: bool) -> i64 {
    if server_enabled { 1 } else { 0 }
}

/// Save-error notice: 1 = show SnackBar, 0 = stay silent. Dart reads
/// `context.mounted` after the failed await, inside the catch.
#[flutter_rust_bridge::frb(sync)]
pub fn ssmm_error_notice_code(context_mounted: bool) -> i64 {
    if context_mounted { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ssmm_codes() {
        for enabled in [false, true] {
            let want = if enabled { 1 } else { 0 };
            assert_eq!(ssmm_tooltip_code(enabled), want);
            assert_eq!(ssmm_icon_code(enabled), want);
            assert_eq!(ssmm_checked_item_code(enabled), want);
        }
        assert_eq!(ssmm_error_notice_code(true), 1);
        assert_eq!(ssmm_error_notice_code(false), 0);
    }
}
