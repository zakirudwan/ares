//! Pure decisions from `nextgen/ui/slash_command_info.dart`.
//! Only flags/codes cross; l10n text, session id and catalog stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngsci_catalog_owner_code(has_custom_catalog: bool) -> i64 {
    // 0 widget catalog (use, never dispose), 1 own catalog (create, dispose).
    if has_custom_catalog { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngsci_note_code(shows_sent_as_message_note: bool) -> i64 {
    if shows_sent_as_message_note { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn slash_command_info_match_dart() {
        assert_eq!(ngsci_catalog_owner_code(true), 0);
        assert_eq!(ngsci_catalog_owner_code(false), 1);
        assert_eq!(ngsci_note_code(true), 1);
        assert_eq!(ngsci_note_code(false), 0);
    }
}
