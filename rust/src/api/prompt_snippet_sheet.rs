//! Prompt snippet sheet decisions from
//! `lib/core/widgets/prompt_snippet_sheet.dart`.
//!
//! Widget tree, l10n text and snippet text stay Dart; only the
//! selection-valid flag and UTF-16 code-unit counts cross.

/// Caret offset after inserting a snippet: a valid selection
/// lands the caret after the inserted text, an invalid one at
/// the end of the result; always clamped into the result.
/// Impossible counts decline with -1.
#[flutter_rust_bridge::frb(sync)]
pub fn pss_caret_offset(
    selection_valid: bool,
    selection_start: i64,
    snippet_len: i64,
    next_len: i64,
) -> i64 {
    if snippet_len < 0 || next_len < 0 || (selection_valid && selection_start < 0) {
        return -1;
    }
    let raw = if selection_valid {
        match selection_start.checked_add(snippet_len) {
            Some(v) => v,
            None => return -1,
        }
    } else {
        next_len
    };
    raw.clamp(0, next_len)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pss_codes() {
        // Valid selection in the middle: caret after inserted text.
        assert_eq!(pss_caret_offset(true, 5, 10, 100), 15);
        // Valid but out of range: clamped to the result length
        // (asymmetry pinned, not "fixed" to next_len directly).
        assert_eq!(pss_caret_offset(true, 500, 10, 100), 100);
        assert_eq!(pss_caret_offset(true, 95, 10, 100), 100);
        // Invalid selection: end of the result.
        assert_eq!(pss_caret_offset(false, -1, 10, 100), 100);
        assert_eq!(pss_caret_offset(false, 0, 0, 0), 0);
        assert_eq!(pss_caret_offset(true, 0, 0, 0), 0);
        // Impossible counts decline.
        assert_eq!(pss_caret_offset(true, -1, 10, 100), -1);
        assert_eq!(pss_caret_offset(true, 0, -1, 100), -1);
        assert_eq!(pss_caret_offset(false, 0, 10, -1), -1);
        // Overflow declines.
        assert_eq!(pss_caret_offset(true, i64::MAX, 1, i64::MAX), -1);
    }
}
