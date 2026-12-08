//! Workspace pop-out identity validation and key plans.
//!
//! Pipe watching, process launch and the Dart originals stay in Dart.

fn id_ok(value: &str) -> bool {
    if value.is_empty() || value.len() > 200 {
        return false;
    }
    let mut chars = value.chars();
    let first = chars.next().unwrap_or(' ');
    if !(first.is_ascii_alphanumeric() || first == '_') {
        return false;
    }
    chars.all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '.' || c == '-')
}

/// Pop-out id code: 1 valid, 0 invalid. Exact Dart rule: at most 200
/// chars and matching ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ (non-ASCII fails).
#[flutter_rust_bridge::frb(sync)]
pub fn popout_id_code(value: String) -> i32 {
    i32::from(id_ok(&value))
}

/// Pop-out target key: the exact Dart jsonEncode of the identity map, or
/// None when any id is invalid (profile may be empty). Valid ids need no
/// JSON escaping, so the encoding is a plain interpolation.
#[flutter_rust_bridge::frb(sync)]
pub fn popout_target_key(
    connection_id: String,
    session_id: String,
    profile: String,
    next_gen: bool,
) -> Option<String> {
    if !id_ok(&connection_id)
        || !id_ok(&session_id)
        || (!profile.is_empty() && !id_ok(&profile))
    {
        return None;
    }
    Some(format!(
        "{{\"connectionId\":\"{connection_id}\",\"sessionId\":\"{session_id}\",\"profile\":\"{profile}\",\"nextGen\":{next_gen}}}"
    ))
}

/// Completion-cue key "connection|session", or None on an invalid id.
#[flutter_rust_bridge::frb(sync)]
pub fn popout_cue_key(connection_id: String, session_id: String) -> Option<String> {
    if !id_ok(&connection_id) || !id_ok(&session_id) {
        return None;
    }
    Some(format!("{connection_id}|{session_id}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn popout_id_matches_dart() {
        assert_eq!(popout_id_code("c".into()), 1);
        assert_eq!(popout_id_code("s-1.x_y".into()), 1);
        assert_eq!(popout_id_code("_a".into()), 1);
        assert_eq!(popout_id_code("".into()), 0);
        assert_eq!(popout_id_code("-a".into()), 0);
        assert_eq!(popout_id_code(".a".into()), 0);
        assert_eq!(popout_id_code("a/b".into()), 0);
        assert_eq!(popout_id_code("a b".into()), 0);
        assert_eq!(popout_id_code("é".into()), 0);
        assert_eq!(popout_id_code("a".repeat(200)), 1);
        assert_eq!(popout_id_code("a".repeat(201)), 0);
    }

    #[test]
    fn popout_keys_match_dart() {
        assert_eq!(
            popout_target_key("c".into(), "s-1".into(), "work".into(), true).as_deref(),
            Some(
                "{\"connectionId\":\"c\",\"sessionId\":\"s-1\",\"profile\":\"work\",\"nextGen\":true}"
            )
        );
        assert_eq!(
            popout_target_key("c".into(), "s".into(), "".into(), false).as_deref(),
            Some(
                "{\"connectionId\":\"c\",\"sessionId\":\"s\",\"profile\":\"\",\"nextGen\":false}"
            )
        );
        assert_eq!(
            popout_target_key("c".into(), "s/x".into(), "".into(), false),
            None
        );
        assert_eq!(popout_cue_key("c".into(), "s-1".into()).as_deref(), Some("c|s-1"));
        assert_eq!(popout_cue_key("".into(), "s".into()), None);
    }
}
