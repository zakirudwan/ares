//! New-chat decision plans from `lib/core/utils/new_chat_options.dart`.
//!
//! Project/session objects and localized strings stay Dart; Dart
//! keeps the original decisions as fallback when the native library
//! is unavailable or a plan declines.

/// Dart `buildNewChatOptions` blocker: -1 none, 0 still loading,
/// 1 gateway unsupported, 2 create a project first. Support codes
/// follow the Dart enum order (unknown, native, unsupported).
#[flutter_rust_bridge::frb(sync)]
pub fn new_chat_blocker_plan(support_code: i32, archived: Vec<bool>) -> i32 {
    match support_code {
        0 => 0,
        2 => 1,
        1 => {
            if archived.iter().any(|flag| !flag) {
                -1
            } else {
                2
            }
        }
        _ => -2,
    }
}

/// Dart `buildNewChatDraft` plan: `[]` decline, else
/// `[error, id, title_code, project_name]` with error 0 none,
/// 1 blank session id, 2 project required; title 0 quick,
/// 1 plain new chat, 2 named new chat. Mode 0 project, 1 quick.
/// Non-ASCII ids/names decline so Dart keeps Unicode trim.
#[flutter_rust_bridge::frb(sync)]
pub fn new_chat_draft_plan(
    mode_code: i32,
    session_id: String,
    has_project: bool,
    project_name: String,
) -> Vec<String> {
    if !session_id.is_ascii() || (has_project && !project_name.is_ascii()) {
        return Vec::new();
    }
    let id = session_id.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}');
    if id.is_empty() {
        return vec!["1".into(), String::new(), "0".into(), String::new()];
    }
    let is_quick = mode_code == 1;
    if !is_quick && !has_project {
        return vec!["2".into(), id.into(), "0".into(), String::new()];
    }
    let name = if has_project {
        project_name.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}')
    } else {
        ""
    };
    let title_code = if is_quick {
        0
    } else if name.is_empty() {
        1
    } else {
        2
    };
    vec![
        "0".into(),
        id.into(),
        title_code.to_string(),
        if is_quick || name.is_empty() {
            String::new()
        } else {
            name.into()
        },
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blocker_matches_dart() {
        assert_eq!(new_chat_blocker_plan(0, vec![false]), 0);
        assert_eq!(new_chat_blocker_plan(2, vec![false]), 1);
        assert_eq!(new_chat_blocker_plan(1, vec![true, true]), 2);
        assert_eq!(new_chat_blocker_plan(1, vec![true, false]), -1);
        assert_eq!(new_chat_blocker_plan(1, vec![]), 2);
    }

    #[test]
    fn draft_matches_dart() {
        assert_eq!(
            new_chat_draft_plan(1, " abc ".into(), true, "Proj".into()),
            vec!["0", "abc", "0", ""]
        );
        assert_eq!(
            new_chat_draft_plan(0, "abc".into(), true, " Proj ".into()),
            vec!["0", "abc", "2", "Proj"]
        );
        assert_eq!(new_chat_draft_plan(0, "  ".into(), false, String::new())[0], "1");
        assert_eq!(new_chat_draft_plan(0, "abc".into(), false, String::new())[0], "2");
        assert!(new_chat_draft_plan(0, "åbc".into(), true, "P".into()).is_empty());
    }
}
