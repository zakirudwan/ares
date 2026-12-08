//! Workspace path and git review validators, ported from
//! `isSafeWorkspacePath` / `normalizeWorkspaceCwd` / `_canonicalPath` in
//! `lib/core/services/remote_workspace.dart` and `_gitRelative` /
//! `_gitBranch` / `_gitStatus` / `_commitMessage` /
//! `draftGitCommitMessage` in `lib/core/services/workspace_git.dart`.
//!
//! Pure string decisions only: binding, transport, file permission and
//! every git action stay Dart. Length limits count UTF-16 code units,
//! matching Dart `String.length`, and trimming uses Dart's whitespace
//! set, not Rust's.

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

/// Dart `String.trim` whitespace set.
fn is_dart_space(c: char) -> bool {
    matches!(
        c,
        '\u{0009}'..='\u{000d}'
            | '\u{0020}'
            | '\u{00a0}'
            | '\u{1680}'
            | '\u{2000}'..='\u{200a}'
            | '\u{2028}'
            | '\u{2029}'
            | '\u{202f}'
            | '\u{205f}'
            | '\u{3000}'
            | '\u{feff}'
    )
}

fn dart_trim(text: &str) -> &str {
    text.trim_matches(is_dart_space)
}

fn has_control(text: &str) -> bool {
    text.chars().any(|c| (c as u32) <= 0x1f || c == '\u{7f}')
}

fn drive_prefix(path: &str) -> bool {
    let bytes = path.as_bytes();
    bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'\\' || bytes[2] == b'/')
}

fn canonical_path(path: &str) -> bool {
    if path.is_empty() || dart_trim(path) != path || has_control(path) {
        return false;
    }
    // Dart also rejects %XX escapes anywhere in the path.
    let bytes = path.as_bytes();
    for i in 0..bytes.len().saturating_sub(2) {
        if bytes[i] == b'%'
            && bytes[i + 1].is_ascii_hexdigit()
            && bytes[i + 2].is_ascii_hexdigit()
        {
            return false;
        }
    }
    let drive = drive_prefix(path);
    let unc = path.starts_with("\\\\");
    if !drive && !unc && !path.starts_with('/') {
        return false;
    }
    if path.starts_with("//") || path.starts_with("\\\\?\\") || path.starts_with("\\\\.\\") {
        return false;
    }
    let components: Vec<&str> = if drive || unc {
        path.split(['\\', '/']).collect()
    } else {
        path.split('/').collect()
    };
    if unc && (components.len() < 4 || components[2].is_empty() || components[3].is_empty()) {
        return false;
    }
    let rest = &components[if unc { 2 } else { 1 }..];
    if rest.len() == 1 && rest[0].is_empty() {
        return true;
    }
    rest.iter()
        .all(|part| !part.is_empty() && *part != "." && *part != "..")
}

fn reserved_windows_name(segment: &str) -> bool {
    let lower = segment.to_ascii_lowercase();
    let stem = lower.split('.').next().unwrap_or("");
    // Dart regex is ^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$):
    // the reserved word must be the whole segment or end at a dot.
    let whole_or_dot = lower.len() == stem.len() || lower.as_bytes().get(stem.len()) == Some(&b'.');
    if !whole_or_dot {
        return false;
    }
    matches!(stem, "con" | "prn" | "aux" | "nul")
        || (stem.len() == 4
            && (stem.starts_with("com") || stem.starts_with("lpt"))
            && stem.as_bytes()[3].is_ascii_digit()
            && stem.as_bytes()[3] != b'0')
}

/// Port of `isSafeWorkspacePath`: literal host-native absolute paths only,
/// never URLs, network-device names, escaped separators, or Windows
/// alternate streams.
#[flutter_rust_bridge::frb(sync)]
pub fn is_safe_workspace_path(path: String) -> bool {
    if !canonical_path(&path) || path.starts_with("\\\\") || path.contains('%') {
        return false;
    }
    let windows = !path.starts_with('/');
    let rest = if windows {
        // Canonical + not UNC + not POSIX means a drive prefix, all ASCII.
        &path[3..]
    } else {
        &path[1..]
    };
    if !windows && rest.contains('\\') {
        return false;
    }
    if rest.contains(':') {
        return false;
    }
    rest.split(['/', '\\']).all(|segment| {
        dart_trim(segment) == segment
            && (!windows || (!segment.ends_with('.') && !reserved_windows_name(segment)))
    })
}

/// Port of `normalizeWorkspaceCwd`: one trailing separator is the same
/// directory; anything else stays untouched.
#[flutter_rust_bridge::frb(sync)]
pub fn normalize_workspace_cwd(path: String) -> String {
    if utf16_len(&path) > 1 && (path.ends_with('/') || path.ends_with('\\')) {
        let stripped = &path[..path.len() - 1];
        if !stripped.ends_with(':') && !stripped.ends_with('\\') {
            return stripped.to_string();
        }
    }
    path
}

/// Port of `_gitRelative`: a repository-relative path Git can return.
#[flutter_rust_bridge::frb(sync)]
pub fn git_relative_ok(file: String) -> bool {
    git_relative(&file)
}

fn git_relative(file: &str) -> bool {
    if file.is_empty() || utf16_len(file) > 1024 {
        return false;
    }
    if file.starts_with('/') || file.starts_with('\\') {
        return false;
    }
    if drive_prefix(file) {
        return false;
    }
    if has_control(file) {
        return false;
    }
    let mut parts: Vec<&str> = file.split(['/', '\\']).collect();
    if parts.last().is_some_and(|part| part.is_empty()) {
        parts.pop();
    }
    if parts.is_empty() {
        return false;
    }
    parts
        .iter()
        .all(|part| !part.is_empty() && *part != "." && *part != "..")
}

/// Port of `_gitBranch`: `git check-ref-format` rules, including `@`
/// inside a name.
#[flutter_rust_bridge::frb(sync)]
pub fn git_branch_ok(name: String) -> bool {
    if name.is_empty() || utf16_len(&name) > 200 || name == "@" {
        return false;
    }
    if name.starts_with('/')
        || name.ends_with('/')
        || name.ends_with('.')
        || name.contains("..")
        || name.contains("//")
        || name.contains("@{")
        || name.contains('\\')
    {
        return false;
    }
    if name.chars().any(|c| {
        (c as u32) <= 0x20 || c == '\u{7f}' || matches!(c, '~' | '^' | ':' | '?' | '*' | '[')
    }) {
        return false;
    }
    name.split('/').all(|part| {
        !part.is_empty() && !part.starts_with('.') && !part.ends_with(".lock")
    })
}

/// Port of `_gitStatus`: known porcelain letters pass, any other single
/// ASCII letter is shown as `changed`, anything else is not a row.
#[flutter_rust_bridge::frb(sync)]
pub fn git_status_shown(status: String) -> Option<String> {
    const KNOWN: [&str; 8] = ["M", "A", "D", "R", "C", "T", "U", "?"];
    if KNOWN.contains(&status.as_str()) {
        return Some(status);
    }
    let bytes = status.as_bytes();
    if bytes.len() == 1 && bytes[0].is_ascii_alphabetic() {
        return Some("changed".to_string());
    }
    None
}

/// Port of `_commitMessage`.
#[flutter_rust_bridge::frb(sync)]
pub fn commit_message_ok(message: String) -> bool {
    let trimmed = dart_trim(&message);
    if trimmed.is_empty() || utf16_len(trimmed) > 2000 {
        return false;
    }
    !trimmed.chars().any(|c| {
        matches!(c as u32, 0x00..=0x08 | 0x0b | 0x0c | 0x0e..=0x1f | 0x7f)
    })
}

/// Port of `draftGitCommitMessage`: a commit subject drafted from the
/// paths in a diff; no model is called.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_git_commit_message(diff: String, avoid: String) -> String {
    let mut files: Vec<String> = Vec::new();
    for line in diff.split('\n') {
        let mut path: Option<&str> = None;
        if let Some(rest) = line.strip_prefix("diff --git ") {
            if let Some(mark) = rest.rfind(" b/") {
                path = Some(dart_trim(&rest[mark + 3..]));
            }
        } else if line.starts_with("#   ") && !line.starts_with("#   ...") {
            path = Some(dart_trim(&line[4..]));
        }
        if let Some(path) = path {
            if git_relative(path) && !files.iter().any(|file| file == path) {
                files.push(path.to_string());
            }
        }
    }
    if files.is_empty() {
        return String::new();
    }
    let summary = if files.len() == 1 {
        format!("Update {}", files[0])
    } else {
        format!(
            "Update {} files\n\n{}",
            files.len(),
            files[..files.len().min(12)].join("\n")
        )
    };
    if summary == dart_trim(&avoid) {
        format!("{summary}\n")
    } else {
        summary
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn safe_workspace_paths() {
        for ok in [
            "/home/user/project",
            "/",
            "/home/user/my project",
            "C:\\Users\\me\\project",
            "C:/Users/me",
            "D:\\",
            "/home/user/.hidden",
        ] {
            assert!(is_safe_workspace_path(ok.to_string()), "{ok}");
        }
        for bad in [
            "",
            "relative/path",
            "/home/../etc",
            "/home/./etc",
            "/home//etc",
            "//server/share",
            "\\\\server\\share",
            "\\\\?\\C:\\x",
            "/home/user/%2e%2e",
            "/home/user/100%",
            "/home/user/a:b",
            "/home/user\\back",
            "C:\\Users\\CON",
            "C:\\Users\\con.txt",
            "C:\\Users\\com1",
            "C:\\Users\\lpt9.log",
            "C:\\Users\\name.",
            "C:\\Users\\ spaced",
            "/home/user/trailing ",
            " /home/user",
            "/home/user/\u{feff}",
        ] {
            assert!(!is_safe_workspace_path(bad.to_string()), "{bad:?}");
        }
        // Not reserved: longer stems and com0/lpt0 pass Dart's regex.
        assert!(is_safe_workspace_path("C:\\Users\\console".into()));
        assert!(is_safe_workspace_path("C:\\Users\\com0".into()));
        assert!(is_safe_workspace_path("C:\\Users\\com10".into()));
    }

    #[test]
    fn normalize_cwd() {
        assert_eq!(normalize_workspace_cwd("/a/b/".into()), "/a/b");
        assert_eq!(normalize_workspace_cwd("/".into()), "/");
        assert_eq!(normalize_workspace_cwd("C:\\".into()), "C:\\");
        assert_eq!(normalize_workspace_cwd("/a/b".into()), "/a/b");
        assert_eq!(normalize_workspace_cwd("/a//".into()), "/a/");
    }

    #[test]
    fn git_validators() {
        for ok in ["main", "feature/x-1", "a@b", "release/1.2"] {
            assert!(git_branch_ok(ok.into()), "{ok}");
        }
        for bad in [
            "",
            "@",
            "/main",
            "main/",
            "main.",
            "a..b",
            "a//b",
            "a@{b",
            "a\\b",
            "a b",
            "a~b",
            ".hidden",
            "x/.hidden",
            "x.lock",
            "x/y.lock",
        ] {
            assert!(!git_branch_ok(bad.into()), "{bad}");
        }
        assert_eq!(git_status_shown("M".into()).as_deref(), Some("M"));
        assert_eq!(git_status_shown("?".into()).as_deref(), Some("?"));
        assert_eq!(git_status_shown("Z".into()).as_deref(), Some("changed"));
        assert_eq!(git_status_shown("MM".into()), None);
        assert_eq!(git_status_shown("".into()), None);
        assert_eq!(git_status_shown("1".into()), None);

        assert!(commit_message_ok("fix: thing\n\nbody".into()));
        assert!(!commit_message_ok("   ".into()));
        assert!(!commit_message_ok("bad\u{0007}bell".into()));
        assert!(commit_message_ok("tab\tok".into()));
    }

    #[test]
    fn draft_message_golden() {
        // Golden case from test/turn_changed_files_test.dart.
        let diff = "\ndiff --git a/src/app.dart b/src/app.dart\n--- a/src/app.dart\n+++ b/src/app.dart\n+line\n# New (untracked) files:\n#   notes.txt\n";
        assert_eq!(
            draft_git_commit_message(diff.into(), String::new()),
            "Update 2 files\n\nsrc/app.dart\nnotes.txt"
        );
        assert!(draft_git_commit_message(
            diff.into(),
            "Update 2 files\n\nsrc/app.dart\nnotes.txt".into()
        )
        .ends_with('\n'));
        assert_eq!(
            draft_git_commit_message("no paths here".into(), String::new()),
            ""
        );
        assert_eq!(
            draft_git_commit_message(
                "diff --git a/x.txt b/x.txt\n".into(),
                String::new()
            ),
            "Update x.txt"
        );
        // Unsafe paths in a diff are not drafted.
        assert_eq!(
            draft_git_commit_message(
                "diff --git a/../evil b/../evil\n".into(),
                String::new()
            ),
            ""
        );
    }
}
