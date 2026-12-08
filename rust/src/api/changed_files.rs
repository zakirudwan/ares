//! Turn changed-files plans.
//!
//! JSON decoding and Dart originals stay in Dart.

/// Dart `turnFileEditTools` membership: 1 edit tool, 0 not.
#[flutter_rust_bridge::frb(sync)]
pub fn changed_file_edit_tool_code(name: String) -> i32 {
    i32::from(matches!(name.as_str(), "edit_file" | "patch" | "write_file"))
}

/// Dart `_diffStats`: added then removed line counts, header
/// lines starting with triple plus or minus excluded.
#[flutter_rust_bridge::frb(sync)]
pub fn changed_file_diff_stats(diff: String) -> Vec<i32> {
    let mut added = 0;
    let mut removed = 0;
    for line in diff.split('\n') {
        if line.starts_with('+') && !line.starts_with("+++") {
            added += 1;
        } else if line.starts_with('-') && !line.starts_with("---") {
            removed += 1;
        }
    }
    vec![added, removed]
}

/// Dart `_basename`: backslashes normalized, last non-empty
/// segment, whole normalized path when no segment. Declines
/// None on non-ASCII so Dart trim semantics stay exact.
#[flutter_rust_bridge::frb(sync)]
pub fn changed_file_basename_plan(path: String) -> Option<String> {
    if !path.is_ascii() {
        return None;
    }
    let normalized = path.replace('\\', "/");
    let normalized = normalized.trim();
    match normalized.split('/').filter(|part| !part.is_empty()).last() {
        Some(part) => Some(part.to_string()),
        None => Some(normalized.to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn changed_files_match_dart() {
        assert_eq!(changed_file_edit_tool_code("patch".into()), 1);
        assert_eq!(changed_file_edit_tool_code("read_file".into()), 0);
        assert_eq!(
            changed_file_diff_stats("+++ b/x\n+a\n+b\n--- a/x\n-c\n ctx".into()),
            vec![2, 1]
        );
        assert_eq!(changed_file_diff_stats(String::new()), vec![0, 0]);
        assert_eq!(
            changed_file_basename_plan("a\\b\\c.txt".into()).as_deref(),
            Some("c.txt")
        );
        assert_eq!(
            changed_file_basename_plan("/a/b/".into()).as_deref(),
            Some("b")
        );
        assert_eq!(changed_file_basename_plan("///".into()).as_deref(), Some("///"));
        assert_eq!(changed_file_basename_plan("caf\u{e9}/x".into()), None);
    }
}
