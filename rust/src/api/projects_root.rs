//! Projects root resolution plan.
//!
//! Dart keeps the dashboard read, the configured-root callback,
//! the error object and the original logic as fallback. Only the
//! precedence decision moves: locked root, then configured root,
//! then the server default.

fn trim_declines(s: &str) -> bool {
    s.chars().any(|c| !c.is_ascii() && (c.is_whitespace() || c == '\u{feff}'))
}

/// Drops trailing separators without emptying a bare root,
/// exactly as Dart trimTrailingSlash.
fn trim_trailing_slash(path: &str) -> &str {
    let mut end = path.len();
    let bytes = path.as_bytes();
    // Dart counts UTF-16 code units; a trailing separator is
    // ASCII, and end > 1 code unit differs from end > 1 byte
    // only when what remains is a single multi-byte character,
    // which has no trailing separator left to drop.
    while end > 1 && (bytes[end - 1] == b'/' || bytes[end - 1] == b'\\') {
        end -= 1;
    }
    &path[..end]
}

/// Resolution plan: [source_code, path, locked_root,
/// server_default], empty string meaning null. Source codes:
/// 0 locked, 1 configured, 2 serverDefault, 3 unavailable.
/// A single "-1" declines to Dart fallback. Inputs are the raw
/// dashboard locked_root and path plus the configured root;
/// empty string means absent or not a string in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_root_plan(
    locked_root: String,
    home: String,
    configured_root: String,
) -> Vec<String> {
    if trim_declines(&locked_root) || trim_declines(&home) || trim_declines(&configured_root) {
        return vec!["-1".to_string()];
    }
    let home_trimmed = home.trim();
    let server_default = if home_trimmed.is_empty() {
        String::new()
    } else {
        format!("{}/Projects", trim_trailing_slash(home_trimmed))
    };
    let locked_trimmed = locked_root.trim();
    if !locked_trimmed.is_empty() {
        let locked = trim_trailing_slash(locked_trimmed).to_string();
        return vec!["0".to_string(), locked.clone(), locked, server_default];
    }
    let configured = configured_root.trim();
    if !configured.is_empty() {
        return vec![
            "1".to_string(),
            trim_trailing_slash(configured).to_string(),
            String::new(),
            server_default,
        ];
    }
    if !server_default.is_empty() {
        return vec![
            "2".to_string(),
            server_default.clone(),
            String::new(),
            server_default,
        ];
    }
    vec![
        "3".to_string(),
        String::new(),
        String::new(),
        String::new(),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn precedence() {
        assert_eq!(
            projects_root_plan("/locked/".into(), "/home/u".into(), "/cfg".into()),
            vec!["0", "/locked", "/locked", "/home/u/Projects"]
        );
        assert_eq!(
            projects_root_plan("".into(), "/home/u/".into(), " /cfg// ".into()),
            vec!["1", "/cfg", "", "/home/u/Projects"]
        );
        assert_eq!(
            projects_root_plan("  ".into(), "/home/u".into(), "".into()),
            vec!["2", "/home/u/Projects", "", "/home/u/Projects"]
        );
        assert_eq!(
            projects_root_plan("".into(), "".into(), "".into()),
            vec!["3", "", "", ""]
        );
        assert_eq!(
            projects_root_plan("/".into(), "".into(), "".into()),
            vec!["0", "/", "/", ""]
        );
        assert_eq!(
            projects_root_plan("".into(), "".into(), r"C:\work\\".into()),
            vec!["1", r"C:\work", "", ""]
        );
    }
}
