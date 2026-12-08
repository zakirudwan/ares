//! Profile file-save routing and memory repository validation.
//!
//! Dart keeps the file picker, file writes, HTTP client and the
//! original logic as fallback. Only the decisions move.

/// Save routing bitmask: 1 = pass no bytes to the picker (the
/// Linux portal only returns a destination), 2 = write the bytes
/// to the selected path afterwards.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_save_plan(is_linux: bool, has_path: bool) -> i32 {
    let mut plan = 0;
    if is_linux {
        plan |= 1;
        if has_path {
            plan |= 2;
        }
    }
    plan
}

/// Destination check: 0 ok, 1 invalid destination (not absolute
/// or empty archive), 2 choose a regular file. Type codes:
/// 0 file, 1 not found, anything else is rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_destination_code(is_absolute: bool, bytes_empty: bool, type_code: i32) -> i32 {
    if !is_absolute || bytes_empty {
        return 1;
    }
    if type_code != 0 && type_code != 1 {
        return 2;
    }
    0
}

/// Profile plan: empty vec declines (non-ASCII, so Dart keeps
/// its Unicode trim), one empty string means no profile, one
/// non-empty string is the trimmed profile.
#[flutter_rust_bridge::frb(sync)]
pub fn memory_profile_plan(profile: String) -> Vec<String> {
    if !profile.is_ascii() {
        return Vec::new();
    }
    let trimmed = profile
        .trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}' || c == '\u{c}');
    vec![trimmed.to_string()]
}

/// Dashboard path prefix: the root path means no prefix.
#[flutter_rust_bridge::frb(sync)]
pub fn memory_path_prefix(path: String) -> String {
    if path == "/" {
        String::new()
    } else {
        path
    }
}

/// Full-fact validation: 1 ok, 0 invalid response, -1 decline
/// (non-ASCII content, so Dart keeps its Unicode trim).
#[flutter_rust_bridge::frb(sync)]
pub fn memory_full_fact_code(
    ok: bool,
    kind_is_memory: bool,
    id_matches: bool,
    content_is_string: bool,
    content: String,
    fact_content: String,
) -> i32 {
    if !content.is_ascii() {
        return -1;
    }
    let trimmed = content
        .trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}' || c == '\u{c}');
    if !ok
        || !kind_is_memory
        || !id_matches
        || !content_is_string
        || trimmed.is_empty()
        || !content.starts_with(&fact_content)
    {
        return 0;
    }
    1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_save_matches_dart() {
        assert_eq!(profile_save_plan(false, false), 0);
        assert_eq!(profile_save_plan(false, true), 0);
        assert_eq!(profile_save_plan(true, false), 1);
        assert_eq!(profile_save_plan(true, true), 3);
        assert_eq!(profile_destination_code(true, false, 0), 0);
        assert_eq!(profile_destination_code(true, false, 1), 0);
        assert_eq!(profile_destination_code(false, false, 0), 1);
        assert_eq!(profile_destination_code(true, true, 0), 1);
        assert_eq!(profile_destination_code(true, false, 2), 2);
    }

    #[test]
    fn memory_plans_match_dart() {
        assert_eq!(memory_profile_plan("  work ".into()), vec!["work"]);
        assert_eq!(memory_profile_plan("   ".into()), vec![""]);
        assert!(memory_profile_plan("café".into()).is_empty());
        assert_eq!(memory_path_prefix("/".into()), "");
        assert_eq!(memory_path_prefix("/dash".into()), "/dash");
        assert_eq!(
            memory_full_fact_code(true, true, true, true, "fact more".into(), "fact".into()),
            1
        );
        assert_eq!(
            memory_full_fact_code(false, true, true, true, "fact".into(), "fact".into()),
            0
        );
        assert_eq!(
            memory_full_fact_code(true, true, true, true, "  ".into(), "".into()),
            0
        );
        assert_eq!(
            memory_full_fact_code(true, true, true, true, "other".into(), "fact".into()),
            0
        );
        assert_eq!(
            memory_full_fact_code(true, true, true, true, "café".into(), "caf".into()),
            -1
        );
    }
}
