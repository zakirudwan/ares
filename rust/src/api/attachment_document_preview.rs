//! Attachment document preview decisions from
//! `lib/core/widgets/attachment_document_preview.dart`.
//!
//! Widget tree, l10n text, bytes/extension/loader identity and
//! callbacks stay Dart; only flags and literal mode codes cross.
//! The Dart side computes each flag behind the original
//! short-circuit guards, so equality/getters are evaluated
//! exactly when the original evaluated them. Unknown modes
//! decline with -1.

/// Update branch: 0 unchanged (all three same, `running`
/// ignored), 1 changed while running (coalesce, no parallel
/// parser), 2 changed and idle (start a load).
#[flutter_rust_bridge::frb(sync)]
pub fn adp_update_code(
    same_bytes: bool,
    same_extension: bool,
    same_loader: bool,
    running: bool,
) -> i64 {
    if same_bytes && same_extension && same_loader {
        0
    } else if running {
        1
    } else {
        2
    }
}

/// Load state machine: mode 0 is the entry gate (1 proceed,
/// 0 return; `generation_matches` ignored), mode 1 is
/// completion (0 unmounted, return without clearing running;
/// 1 stale generation, clear and respawn; 2 current, clear
/// and apply). Any other mode declines.
#[flutter_rust_bridge::frb(sync)]
pub fn adp_load_gate_code(
    mode_code: i64,
    running: bool,
    mounted: bool,
    generation_matches: bool,
) -> i64 {
    match mode_code {
        0 => i64::from(!running && mounted),
        1 => {
            if !mounted {
                0
            } else if generation_matches {
                2
            } else {
                1
            }
        }
        _ => -1,
    }
}

/// Body branch: 0 loading, 1 failed message, 2 empty message,
/// 3 selectable text. Failed wins over empty; no content is
/// loading whatever the other flags say. The truncated banner
/// is orthogonal and stays Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn adp_body_code(has_content: bool, failed: bool, is_empty: bool) -> i64 {
    if !has_content {
        0
    } else if failed {
        1
    } else if is_empty {
        2
    } else {
        3
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adp_codes() {
        // Unchanged ignores running.
        assert_eq!(adp_update_code(true, true, true, false), 0);
        assert_eq!(adp_update_code(true, true, true, true), 0);
        // Any difference is a change; running coalesces.
        assert_eq!(adp_update_code(false, false, false, true), 1);
        assert_eq!(adp_update_code(false, false, false, false), 2);
        assert_eq!(adp_update_code(true, false, false, true), 1);
        assert_eq!(adp_update_code(true, true, false, false), 2);

        // Entry gate ignores generation_matches.
        assert_eq!(adp_load_gate_code(0, false, true, false), 1);
        assert_eq!(adp_load_gate_code(0, false, true, true), 1);
        assert_eq!(adp_load_gate_code(0, true, true, true), 0);
        assert_eq!(adp_load_gate_code(0, false, false, true), 0);
        assert_eq!(adp_load_gate_code(0, true, false, false), 0);
        // Completion: unmounted wins over generation.
        assert_eq!(adp_load_gate_code(1, true, false, true), 0);
        assert_eq!(adp_load_gate_code(1, true, false, false), 0);
        assert_eq!(adp_load_gate_code(1, true, true, false), 1);
        assert_eq!(adp_load_gate_code(1, true, true, true), 2);
        // Unknown modes decline.
        assert_eq!(adp_load_gate_code(2, false, true, true), -1);
        assert_eq!(adp_load_gate_code(-1, false, true, true), -1);

        // Body: loading without content, failed over empty.
        assert_eq!(adp_body_code(false, false, false), 0);
        assert_eq!(adp_body_code(false, true, true), 0);
        assert_eq!(adp_body_code(true, true, true), 1);
        assert_eq!(adp_body_code(true, true, false), 1);
        assert_eq!(adp_body_code(true, false, true), 2);
        assert_eq!(adp_body_code(true, false, false), 3);
    }
}
