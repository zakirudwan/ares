//! Android launch intent and chat-end affordance plans.
//!
//! Method channels, widgets, l10n and Dart originals stay in Dart.

/// Launch action code: 1 quick chat, 0 other or absent.
#[flutter_rust_bridge::frb(sync)]
pub fn launch_action_code(action: Option<String>) -> i32 {
    i32::from(action.as_deref() == Some("quickChat"))
}

/// Chat-end count code: 1 has new messages, 0 none.
/// Negative counts read as none, matching Dart comparisons.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_end_count_code(new_message_count: i32) -> i32 {
    i32::from(new_message_count > 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn launch_and_chat_end_match_dart() {
        assert_eq!(launch_action_code(Some("quickChat".into())), 1);
        assert_eq!(launch_action_code(Some("other".into())), 0);
        assert_eq!(launch_action_code(None), 0);
        assert_eq!(chat_end_count_code(3), 1);
        assert_eq!(chat_end_count_code(0), 0);
        assert_eq!(chat_end_count_code(-1), 0);
    }
}
