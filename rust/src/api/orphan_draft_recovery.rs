//! Orphan draft recovery decisions from
//! `lib/core/widgets/orphan_draft_recovery.dart`.
//!
//! Widget tree, l10n text, source ids/text and callbacks stay
//! Dart; only flags and literal mode codes cross. The Dart side
//! computes each flag behind the original short-circuit guards,
//! so callbacks/getters are evaluated exactly when the original
//! evaluated them. Unknown modes decline with -1.

/// Build branch: 0 undo button, 1 hidden, 2 menu disabled,
/// 3 menu enabled. The undo branch ignores checking, sources
/// and currency, exactly as the original first `if` did.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn odr_build_code(
    has_undo: bool,
    undo_revision_matches: bool,
    text_empty: bool,
    sources_empty: bool,
    writer_current: bool,
    callback_current: bool,
    checking: bool,
) -> i64 {
    if has_undo && undo_revision_matches && !text_empty {
        return 0;
    }
    if sources_empty || !text_empty || !writer_current || !callback_current {
        return 1;
    }
    if checking {
        2
    } else {
        3
    }
}

/// Recover gate: mode 0 is the entry gate, mode 1 is the
/// `eligible()` recheck after awaits. Returns 1 to proceed,
/// 0 to return; any other mode declines.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn odr_recover_gate_code(
    mode_code: i64,
    current: bool,
    confirmed_empty: bool,
    revision_matches: bool,
    text_empty: bool,
    checking: bool,
    source_known: bool,
) -> i64 {
    let eligible = current && confirmed_empty && revision_matches && text_empty;
    match mode_code {
        1 => i64::from(eligible),
        0 => i64::from(eligible && !checking && source_known),
        _ => -1,
    }
}

/// Undo fence: mode 0 is pre-await (lease not yet asked),
/// mode 1 is post-await with the real lease result. Returns
/// 1 to proceed, 0 to return; any other mode declines.
#[flutter_rust_bridge::frb(sync)]
pub fn odr_undo_gate_code(
    mode_code: i64,
    current: bool,
    revision_matches: bool,
    undo_matches: bool,
    text_matches: bool,
    lease_owned: bool,
) -> i64 {
    let eligible = current && revision_matches && undo_matches && text_matches;
    match mode_code {
        0 => i64::from(eligible),
        1 => i64::from(eligible && lease_owned),
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn odr_codes() {
        // Undo wins over checking/stale/empty sources.
        assert_eq!(odr_build_code(true, true, false, true, false, false, true), 0);
        // Undo needs matching revision and non-empty text.
        assert_eq!(odr_build_code(true, false, true, false, true, true, false), 3);
        assert_eq!(odr_build_code(true, true, true, false, true, true, true), 2);
        // Hidden for each cause.
        assert_eq!(odr_build_code(false, false, true, true, true, true, false), 1);
        assert_eq!(odr_build_code(false, false, false, false, true, true, false), 1);
        assert_eq!(odr_build_code(false, false, true, false, false, true, false), 1);
        assert_eq!(odr_build_code(false, false, true, false, true, false, false), 1);
        // Menu disabled only by checking.
        assert_eq!(odr_build_code(false, false, true, false, true, true, true), 2);
        assert_eq!(odr_build_code(false, false, true, false, true, true, false), 3);

        // Recover: recheck ignores checking/source_known.
        assert_eq!(odr_recover_gate_code(1, true, true, true, true, true, false), 1);
        assert_eq!(odr_recover_gate_code(1, true, true, true, false, false, true), 0);
        assert_eq!(odr_recover_gate_code(1, false, true, true, true, false, true), 0);
        assert_eq!(odr_recover_gate_code(1, true, false, true, true, false, true), 0);
        assert_eq!(odr_recover_gate_code(1, true, true, false, true, false, true), 0);
        // Entry gate also needs not-checking and a known source.
        assert_eq!(odr_recover_gate_code(0, true, true, true, true, false, true), 1);
        assert_eq!(odr_recover_gate_code(0, true, true, true, true, true, true), 0);
        assert_eq!(odr_recover_gate_code(0, true, true, true, true, false, false), 0);
        assert_eq!(odr_recover_gate_code(2, true, true, true, true, false, true), -1);
        assert_eq!(odr_recover_gate_code(-1, true, true, true, true, false, true), -1);

        // Undo: pre-await ignores lease, post-await requires it.
        assert_eq!(odr_undo_gate_code(0, true, true, true, true, false), 1);
        assert_eq!(odr_undo_gate_code(1, true, true, true, true, true), 1);
        assert_eq!(odr_undo_gate_code(1, true, true, true, true, false), 0);
        assert_eq!(odr_undo_gate_code(0, false, true, true, true, true), 0);
        assert_eq!(odr_undo_gate_code(0, true, false, true, true, true), 0);
        assert_eq!(odr_undo_gate_code(0, true, true, false, true, true), 0);
        assert_eq!(odr_undo_gate_code(0, true, true, true, false, true), 0);
        assert_eq!(odr_undo_gate_code(2, true, true, true, true, true), -1);
        assert_eq!(odr_undo_gate_code(-1, true, true, true, true, true), -1);
    }
}
