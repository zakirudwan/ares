//! Copy-id gate and render-scope key plans.
//!
//! Clipboard, widgets and Dart originals stay in Dart
//! as fallback.

/// 1 when a session id may be copied, 0 otherwise,
/// -1 decline on non-ASCII so Dart trim semantics win.
#[flutter_rust_bridge::frb(sync)]
pub fn can_copy_session_id_code(is_local_draft: bool, id: String) -> i32 {
    if !id.is_ascii() {
        return -1;
    }
    (!is_local_draft && !id.trim().is_empty()) as i32
}

/// Connection key: id, NUL, profile (empty for null).
/// None decline on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn render_connection_key_plan(id: String, profile: String) -> Option<String> {
    if !id.is_ascii() || !profile.is_ascii() {
        return None;
    }
    Some(format!("{id}\u{0}{profile}"))
}

/// Chat key: connection key, NUL, chat.
/// None decline on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn render_chat_key_plan(connection: String, chat: String) -> Option<String> {
    if !connection.is_ascii() || !chat.is_ascii() {
        return None;
    }
    Some(format!("{connection}\u{0}{chat}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scope_keys_match_dart() {
        assert_eq!(can_copy_session_id_code(false, "abc".into()), 1);
        assert_eq!(can_copy_session_id_code(true, "abc".into()), 0);
        assert_eq!(can_copy_session_id_code(false, "  ".into()), 0);
        assert_eq!(can_copy_session_id_code(false, "pé".into()), -1);
        assert_eq!(
            render_connection_key_plan("c1".into(), "".into()).unwrap(),
            "c1\u{0}"
        );
        assert_eq!(
            render_connection_key_plan("c1".into(), "p".into()).unwrap(),
            "c1\u{0}p"
        );
        assert!(render_connection_key_plan("pé".into(), "".into()).is_none());
        assert_eq!(
            render_chat_key_plan("c1\u{0}p".into(), "chat".into()).unwrap(),
            "c1\u{0}p\u{0}chat"
        );
    }
}
