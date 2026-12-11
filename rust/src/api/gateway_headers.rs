//! Operator-supplied per-gateway header decisions, flag-only.
//!
//! Dart keeps the header names and values (which may carry
//! secrets), trim, the RFC 7230 token regex, the forbidden-name
//! list, CR/LF stripping, localised issue text and the original
//! logic as fallback. Only guarded boolean flags cross into
//! Rust: each flag is computed in Dart only when the original
//! short-circuit chain reaches it, and stays false otherwise.
//! Impossible flag combinations decline with -1 so Dart falls
//! back to its original decision.

/// Normalize decision for one entry: 1 keep, 0 drop, -1 decline.
/// Guarded flags: `name_valid` only when the trimmed name is
/// non-empty, `forbidden` only when valid, `value_empty` (after
/// CR/LF stripping and trim) only when the name passes.
#[flutter_rust_bridge::frb(sync)]
pub fn gh_entry_code(
    name_empty: bool,
    name_valid: bool,
    forbidden: bool,
    value_empty: bool,
) -> i32 {
    match (name_empty, name_valid, forbidden, value_empty) {
        (true, false, false, false) => 0,
        (false, false, false, false) => 0,
        (false, true, true, false) => 0,
        (false, true, false, true) => 0,
        (false, true, false, false) => 1,
        _ => -1,
    }
}

/// Parse decision for one block line: 0 skip (blank/comment),
/// 1 format, 2 missing name, 3 invalid name, 4 reserved,
/// 5 empty value, 6 keep, -1 decline. Guarded flags follow the
/// original chain: colon search only when not skipped, name
/// checks only with a colon, `forbidden` only when the name is
/// valid, `value_empty` only when not reserved.
#[flutter_rust_bridge::frb(sync)]
pub fn gh_line_code(
    skip: bool,
    has_colon: bool,
    name_empty: bool,
    name_valid: bool,
    forbidden: bool,
    value_empty: bool,
) -> i32 {
    match (skip, has_colon, name_empty, name_valid, forbidden, value_empty) {
        (true, false, false, false, false, false) => 0,
        (false, false, false, false, false, false) => 1,
        (false, true, true, false, false, false) => 2,
        (false, true, false, false, false, false) => 3,
        (false, true, false, true, true, false) => 4,
        (false, true, false, true, false, true) => 5,
        (false, true, false, true, false, false) => 6,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn entry_codes() {
        assert_eq!(gh_entry_code(true, false, false, false), 0);
        assert_eq!(gh_entry_code(false, false, false, false), 0);
        assert_eq!(gh_entry_code(false, true, true, false), 0);
        assert_eq!(gh_entry_code(false, true, false, true), 0);
        assert_eq!(gh_entry_code(false, true, false, false), 1);
        // Impossible under the guarded-flag contract.
        assert_eq!(gh_entry_code(true, true, false, false), -1);
        assert_eq!(gh_entry_code(false, false, true, false), -1);
        assert_eq!(gh_entry_code(false, true, true, true), -1);
    }

    #[test]
    fn line_codes() {
        assert_eq!(gh_line_code(true, false, false, false, false, false), 0);
        assert_eq!(gh_line_code(false, false, false, false, false, false), 1);
        assert_eq!(gh_line_code(false, true, true, false, false, false), 2);
        assert_eq!(gh_line_code(false, true, false, false, false, false), 3);
        assert_eq!(gh_line_code(false, true, false, true, true, false), 4);
        assert_eq!(gh_line_code(false, true, false, true, false, true), 5);
        assert_eq!(gh_line_code(false, true, false, true, false, false), 6);
        assert_eq!(gh_line_code(true, true, false, false, false, false), -1);
        assert_eq!(gh_line_code(false, true, true, true, false, false), -1);
        assert_eq!(gh_line_code(false, true, false, true, true, true), -1);
    }
}
