//! Hermes Project record selection plans.
//!
//! JSON decoding, record objects and the Dart original stay in Dart.

fn is_dart_ascii_whitespace(c: char) -> bool {
    matches!(c, '\t' | '\n' | '\u{b}' | '\u{c}' | '\r' | ' ')
}

/// Trimmed-string plan: an empty vec declines to the Dart original
/// (non-ASCII whitespace, where Dart trim is Unicode-aware), a single
/// empty string means null, otherwise the single trimmed value.
#[flutter_rust_bridge::frb(sync)]
pub fn project_trimmed_plan(value: String) -> Vec<String> {
    if value
        .chars()
        .any(|c| !c.is_ascii() && c.is_whitespace())
    {
        return Vec::new();
    }
    let trimmed = value.trim_matches(is_dart_ascii_whitespace);
    vec![trimmed.to_string()]
}

/// Working-directory plan: -2 means the primary path wins, -1 means no
/// folder, otherwise the folder index (first primary, else first).
#[flutter_rust_bridge::frb(sync)]
pub fn project_working_dir_index(has_primary_path: bool, primary_flags: Vec<bool>) -> i32 {
    if has_primary_path {
        return -2;
    }
    if let Some(i) = primary_flags.iter().position(|f| *f) {
        return i as i32;
    }
    if primary_flags.is_empty() {
        -1
    } else {
        0
    }
}

/// Index of the active project id, or -1 when absent or unresolved.
#[flutter_rust_bridge::frb(sync)]
pub fn project_active_index(ids: Vec<String>, active_present: bool, active: String) -> i32 {
    if !active_present {
        return -1;
    }
    ids.iter()
        .position(|id| *id == active)
        .map(|i| i as i32)
        .unwrap_or(-1)
}

/// Indices of projects whose archived flag equals the wanted value.
#[flutter_rust_bridge::frb(sync)]
pub fn project_filter_indices(archived: Vec<bool>, want_archived: bool) -> Vec<i32> {
    archived
        .iter()
        .enumerate()
        .filter(|(_, flag)| **flag == want_archived)
        .map(|(i, _)| i as i32)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trimmed_plan() {
        assert_eq!(project_trimmed_plan("  a b ".into()), vec!["a b"]);
        assert_eq!(project_trimmed_plan(" \t\n".into()), vec![""]);
        assert_eq!(project_trimmed_plan("caf\u{e9}".into()), vec!["caf\u{e9}"]);
        assert!(project_trimmed_plan("\u{a0}x".into()).is_empty());
    }

    #[test]
    fn selection_plans() {
        assert_eq!(project_working_dir_index(true, vec![true]), -2);
        assert_eq!(project_working_dir_index(false, vec![false, true]), 1);
        assert_eq!(project_working_dir_index(false, vec![false]), 0);
        assert_eq!(project_working_dir_index(false, vec![]), -1);
        let ids = vec!["a".to_string(), "b".to_string()];
        assert_eq!(project_active_index(ids.clone(), true, "b".into()), 1);
        assert_eq!(project_active_index(ids.clone(), true, "z".into()), -1);
        assert_eq!(project_active_index(ids, false, String::new()), -1);
        assert_eq!(
            project_filter_indices(vec![false, true, false], false),
            vec![0, 2]
        );
        assert_eq!(project_filter_indices(vec![false, true], true), vec![1]);
    }
}
