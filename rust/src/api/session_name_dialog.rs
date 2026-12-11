//! Session name dialog decisions from
//! `lib/core/widgets/session_name_dialog.dart`.
//!
//! Dialog/widget tree, l10n and the draft/title/label text stay Dart;
//! only the trimmed-empty flag crosses. Trimming itself stays Dart:
//! Rust never reimplements Dart `trim()` whitespace semantics.

/// Submit availability: 1 = trimmed draft non-empty (button enabled,
/// submit pops the trimmed name), 0 = trimmed draft empty (button
/// disabled, submit is a no-op).
#[flutter_rust_bridge::frb(sync)]
pub fn snd_submit_code(trimmed_empty: bool) -> i64 {
    if trimmed_empty { 0 } else { 1 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snd_codes() {
        assert_eq!(snd_submit_code(true), 0);
        assert_eq!(snd_submit_code(false), 1);
    }
}
