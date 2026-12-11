//! Background report card decisions from
//! `lib/core/widgets/background_report_card.dart`.
//!
//! Widget tree, l10n text, summary/body text and callbacks stay
//! Dart; only issue/summary/expanded flags and a kind code cross.

/// Layout bitmask: bit 1 = issues shown (warning icon, error color,
/// issues line), bit 2 = summary row shown, bit 4 = expanded
/// (collapse label, body children). The flags are independent;
/// summary presence is null-vs-non-null only, an empty summary
/// still renders its row.
#[flutter_rust_bridge::frb(sync)]
pub fn brc_layout_mask(has_issues: bool, summary_present: bool, expanded: bool) -> i64 {
    (if has_issues { 1 } else { 0 })
        | (if summary_present { 2 } else { 0 })
        | (if expanded { 4 } else { 0 })
}

/// Title code, pinned to the Dart kind order task/process = 0/1
/// (reordering that enum requires updating this map). Out of
/// range declines with -1.
#[flutter_rust_bridge::frb(sync)]
pub fn brc_title_code(kind_code: i64) -> i64 {
    if (0..=1).contains(&kind_code) {
        kind_code
    } else {
        -1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn brc_codes() {
        for mask in 0..=7 {
            assert_eq!(
                brc_layout_mask(mask & 1 != 0, mask & 2 != 0, mask & 4 != 0),
                mask
            );
        }
        assert_eq!(brc_title_code(0), 0);
        assert_eq!(brc_title_code(1), 1);
        assert_eq!(brc_title_code(-1), -1);
        assert_eq!(brc_title_code(2), -1);
    }
}
