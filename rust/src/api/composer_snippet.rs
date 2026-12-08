//! Composer prompt snippet insertion plan.
//!
//! Dart keeps the TextSelection and the original logic as
//! fallback. Only the string decision moves.

fn is_dart_ascii_whitespace(c: char) -> bool {
    matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r')
}

/// Dart `insertSnippet`: a valid in-range selection is replaced;
/// otherwise an all-whitespace draft becomes the snippet alone
/// and any other draft gets the snippet appended after a blank
/// line. Non-ASCII input declines with None so Dart keeps its
/// UTF-16 offsets and Unicode trim semantics. A reversed valid
/// selection also declines, preserving the Dart throw.
#[flutter_rust_bridge::frb(sync)]
pub fn insert_snippet_plan(
    current: String,
    selection_valid: bool,
    start: i32,
    end: i32,
    snippet: String,
) -> Option<String> {
    if !current.is_ascii() || !snippet.is_ascii() {
        return None;
    }
    if !selection_valid || start < 0 || end as i64 > current.len() as i64 {
        if current.chars().all(is_dart_ascii_whitespace) {
            return Some(snippet);
        }
        let trimmed = current.trim_end_matches(is_dart_ascii_whitespace);
        return Some(format!("{trimmed}\n\n{snippet}"));
    }
    if end < start {
        return None;
    }
    let (start, end) = (start as usize, end as usize);
    Some(format!("{}{}{}", &current[..start], snippet, &current[end..]))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn insert_snippet_matches_dart() {
        assert_eq!(
            insert_snippet_plan("hello".into(), true, 5, 5, " there".into()),
            Some("hello there".into())
        );
        assert_eq!(
            insert_snippet_plan("hello world".into(), true, 6, 11, "there".into()),
            Some("hello there".into())
        );
        assert_eq!(
            insert_snippet_plan("  \u{b}\n".into(), false, -1, -1, "x".into()),
            Some("x".into())
        );
        assert_eq!(
            insert_snippet_plan("draft \t\n".into(), true, 0, 99, "x".into()),
            Some("draft\n\nx".into())
        );
        assert_eq!(
            insert_snippet_plan("héllo".into(), true, 5, 5, "x".into()),
            None
        );
        assert_eq!(
            insert_snippet_plan("hello".into(), true, 4, 2, "x".into()),
            None
        );
    }
}
