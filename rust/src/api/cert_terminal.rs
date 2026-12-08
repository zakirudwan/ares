//! Client certificate parent path and terminal draft append plans.
//!
//! File objects, widgets and Dart originals stay in Dart. No key
//! material or password ever crosses into Rust.

/// Dart `File(path).parent.path` for POSIX paths. Backslash or
/// non-ASCII declines None so Dart keeps platform semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_parent_path_plan(path: String) -> Option<String> {
    if !path.is_ascii() || path.contains('\\') {
        return None;
    }
    let trimmed = path.trim_end_matches('/');
    if trimmed.is_empty() {
        return Some("/".to_string());
    }
    match trimmed.rfind('/') {
        None => Some(".".to_string()),
        Some(0) => Some("/".to_string()),
        Some(i) => Some(trimmed[..i].to_string()),
    }
}

/// Dart terminal insert draft: empty previous takes text as-is,
/// otherwise previous, newline, text.
#[flutter_rust_bridge::frb(sync)]
pub fn terminal_draft_append_plan(previous: String, text: String) -> String {
    if previous.is_empty() {
        text
    } else {
        format!("{previous}\n{text}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cert_parent_matches_dart() {
        assert_eq!(cert_parent_path_plan("a.pem".into()).as_deref(), Some("."));
        assert_eq!(
            cert_parent_path_plan("/a.pem".into()).as_deref(),
            Some("/")
        );
        assert_eq!(
            cert_parent_path_plan("x/y/cert.pem".into()).as_deref(),
            Some("x/y")
        );
        assert_eq!(
            cert_parent_path_plan("/x/cert.pem".into()).as_deref(),
            Some("/x")
        );
        assert_eq!(cert_parent_path_plan("x\\cert.pem".into()), None);
        assert_eq!(cert_parent_path_plan("caf\u{e9}/cert.pem".into()), None);
    }

    #[test]
    fn terminal_draft_matches_dart() {
        assert_eq!(terminal_draft_append_plan("".into(), "ls".into()), "ls");
        assert_eq!(
            terminal_draft_append_plan("ls".into(), "pwd".into()),
            "ls\npwd"
        );
    }
}
