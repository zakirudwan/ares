//! Slash command notice card decisions from
//! `lib/core/widgets/slash_command_notice_card.dart`.
//!
//! Widget tree, layout constants, theme/token and l10n lookups stay
//! Dart; only the output-empty flag crosses. The command and output
//! text themselves never cross. Emptiness is exact `isEmpty` with no
//! trim: whitespace-only output is shown raw, exactly as Dart.

/// Output body: 1 = l10n no-output label, 0 = raw output text.
#[flutter_rust_bridge::frb(sync)]
pub fn scnc_output_code(output_empty: bool) -> i64 {
    if output_empty { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scnc_codes() {
        assert_eq!(scnc_output_code(true), 1);
        assert_eq!(scnc_output_code(false), 0);
    }
}
