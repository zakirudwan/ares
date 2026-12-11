//! Chat activity bar decisions from
//! `lib/core/widgets/chat_activity_bar.dart`.
//!
//! Widget tree, theme tokens, layout constants and the activity text
//! (user chat content) stay Dart; only the terminal-notice flag crosses.
//! The key strings stay Dart too, selected by the returned code.

/// Bar mode: 1 = terminal notice (info icon, notice key, unbounded
/// lines, no overflow), 0 = activity in progress (spinner, activity
/// key, two lines max, ellipsis overflow).
#[flutter_rust_bridge::frb(sync)]
pub fn cab_mode_code(is_terminal_notice: bool) -> i64 {
    if is_terminal_notice { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cab_codes() {
        assert_eq!(cab_mode_code(true), 1);
        assert_eq!(cab_mode_code(false), 0);
    }
}
