//! Composer emoji completion plans from
//! `lib/core/composer/emoji_completion.dart`.
//!
//! The shortcode map and inserted characters stay Dart; Dart keeps
//! the original logic as fallback. Non-ASCII text/query declines so
//! Dart keeps UTF-16 index and Unicode lowercase semantics.

const CODES: &[&str] = &[
    "smile",
    "joy",
    "thumbsup",
    "thumbsdown",
    "heart",
    "fire",
    "rocket",
    "bug",
    "white_check_mark",
    "x",
    "warning",
    "eyes",
    "tada",
    "wave",
    "thinking",
    "memo",
    "bulb",
    "star",
    "lock",
    "wrench",
];

/// Dart `activeTrigger` plan: `[]` decline, `[-1]` no token, else
/// `[start, caret]`; Dart slices the query itself.
#[flutter_rust_bridge::frb(sync)]
pub fn emoji_active_trigger_plan(text: String, caret: i32, trigger: String) -> Vec<i32> {
    if !text.is_ascii() || !trigger.is_ascii() {
        return Vec::new();
    }
    let bytes = text.as_bytes();
    if trigger.is_empty() || caret < 0 || caret as usize > bytes.len() {
        return vec![-1];
    }
    let caret = caret as usize;
    let mut start = caret;
    while start > 0 {
        let previous = bytes[start - 1];
        if previous == b' ' || previous == b'\n' || previous == b'\t' {
            break;
        }
        start -= 1;
    }
    if start >= bytes.len() || !text[start..].starts_with(&trigger) {
        return vec![-1];
    }
    if caret < start + trigger.len() {
        return vec![-1];
    }
    vec![start as i32, caret as i32]
}

/// Dart `emojiMatches` codes in map order; `[""]` declines
/// (non-ASCII query), Dart maps codes back to characters.
#[flutter_rust_bridge::frb(sync)]
pub fn emoji_match_codes(query: String) -> Vec<String> {
    if !query.is_ascii() {
        return vec![String::new()];
    }
    let needle = query.to_ascii_lowercase();
    CODES
        .iter()
        .filter(|code| needle.is_empty() || code.starts_with(&needle))
        .map(|code| code.to_string())
        .collect()
}

/// Dart `applyInsert` trailing-space decision: -1 decline,
/// 0 no space, 1 append a space after the insert.
#[flutter_rust_bridge::frb(sync)]
pub fn emoji_insert_space_plan(text: String, end: i32) -> i32 {
    if !text.is_ascii() || end < 0 || end as usize > text.len() {
        return -1;
    }
    let bytes = text.as_bytes();
    let end = end as usize;
    i32::from(end < bytes.len() && bytes[end] != b' ' && bytes[end] != b'\n')
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trigger_matches_dart() {
        assert_eq!(emoji_active_trigger_plan("12:30".into(), 5, ":".into()), vec![-1]);
        assert_eq!(emoji_active_trigger_plan("hi :jo".into(), 6, ":".into()), vec![3, 6]);
        assert_eq!(emoji_active_trigger_plan("hi @bo".into(), 6, "@".into()), vec![3, 6]);
        assert!(emoji_active_trigger_plan("hé :jo".into(), 7, ":".into()).is_empty());
        assert_eq!(emoji_active_trigger_plan("hi".into(), 9, ":".into()), vec![-1]);
    }

    #[test]
    fn matches_and_space_match_dart() {
        assert_eq!(emoji_match_codes("jo".into()), vec!["joy".to_string()]);
        assert_eq!(emoji_match_codes("".into()).len(), 20);
        assert_eq!(emoji_match_codes("TH".into()), vec!["thumbsup".to_string(), "thumbsdown".to_string(), "thinking".to_string()]);
        assert_eq!(emoji_match_codes("ñ".into()), vec![String::new()]);
        assert_eq!(emoji_insert_space_plan("a b".into(), 1), 0);
        assert_eq!(emoji_insert_space_plan("ab".into(), 1), 1);
        assert_eq!(emoji_insert_space_plan("ab".into(), 2), 0);
        assert_eq!(emoji_insert_space_plan("é".into(), 1), -1);
    }
}
