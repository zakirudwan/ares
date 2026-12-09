//! Pure decisions from `session_files_view.dart`. Only flags, codes and
//! counts cross the bridge; paths, names, file text and ids stay in Dart
//! (equality and emptiness are computed there).

/// Layout mode: 0 no pane, 1 wide pane, 2 narrow pane.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_layout_mode(has_files: bool, wide: bool) -> i64 {
    if !has_files { 0 } else if wide { 1 } else { 2 }
}

/// Append prefix: 1 newline prefix, 0 plain.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_append_prefix(text_empty: bool) -> i64 { if text_empty { 0 } else { 1 } }

/// Quoting needed when any whitespace or mark was counted in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_needs_quoting(ws_count: i64, mark_count: i64) -> bool {
    ws_count > 0 || mark_count > 0
}

/// Quote choice: 0 raw, 1 backtick, 2 double, 3 single.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_quote_code(needs: bool, has_backtick: bool, has_dquote: bool, has_squote: bool) -> i64 {
    if !needs { 0 } else if !has_backtick { 1 } else if !has_dquote { 2 } else if !has_squote { 3 } else { 0 }
}

/// Reference range: 0 none, 1 single line, 2 span.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_range_code(has_start: bool, has_end: bool, end_eq_start: bool) -> i64 {
    if !has_start { 0 } else if !has_end || end_eq_start { 1 } else { 2 }
}

/// Dirty draft: editing a loaded file whose text differs.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_dirty(editing: bool, has_file: bool, text_eq: bool) -> bool {
    editing && has_file && !text_eq
}

/// Epoch ownership: mounted and epoch equal.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_owns(mounted: bool, epoch_eq: bool) -> bool { mounted && epoch_eq }

/// Rebind when route or owner changed.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_rebind(route_eq: bool, owner_eq: bool) -> bool { !route_eq || !owner_eq }

/// Git pane next state: rising start flag turns it on, never off here.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_git_next(current: bool, new_start: bool, old_start: bool) -> bool {
    current || (new_start && !old_start)
}

/// Failure message: reason code passes, 9 generic.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_failure_code(is_workspace: bool, reason: i64) -> i64 {
    if is_workspace { reason } else { 9 }
}

/// Changed-paths error: 0 rethrow (stale 0, mismatch 1), 1 status note.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_changed_error(reason: i64) -> i64 { if reason == 0 || reason == 1 { 0 } else { 1 } }

/// Re-expand a directory that was expanded before reload.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_reexpand(directory: bool, was_expanded: bool) -> bool { directory && was_expanded }

/// Action gate: target present and not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_act_gate(has_target: bool, busy: bool) -> bool { has_target && !busy }

/// Open action: 0 collapse, 1 load directory, 2 read document.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_open_action(directory: bool, expanded: bool) -> i64 {
    if directory && expanded { 0 } else if directory { 1 } else { 2 }
}

/// Save note source: 1 refusal from target, 0 unavailable note.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_save_note_source(present: bool) -> i64 { if present { 1 } else { 0 } }

/// Show source unless markdown.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_show_source(is_markdown: bool) -> bool { !is_markdown }

/// Reference lines: 0 proceed plain, 1 proceed lines, 2 abort.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_lines_gate(lines: bool, valid: bool, collapsed: bool, editing: bool, entry_matches: bool) -> i64 {
    if !lines { 0 } else if !valid || collapsed || editing || !entry_matches { 2 } else { 1 }
}

/// Line end kept only when it differs from start.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_line_end_kept(start_eq_last: bool) -> bool { !start_eq_last }

/// Reference dispatch: 0 attach, 1 copy relative, 2 copy absolute.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_dispatch(copy: bool, relative: bool) -> i64 {
    if !copy { 0 } else if relative { 1 } else { 2 }
}

/// Dialog proceed: result ok and epoch owned.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_dialog_proceed(result_ok: bool, owns: bool) -> bool { result_ok && owns }

/// Save error: 0 unsupported note, 1 refused, 2 not confirmed.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_save_error(reason: i64) -> i64 {
    // WorkspaceFailure indexes: unsupported 3, ineligible 5.
    if reason == 3 { 0 } else if reason == 5 { 1 } else { 2 }
}

/// Review choice: 0 abort, 1 discard, 2 keep draft.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_review_choice(choice: i64, owns: bool) -> i64 {
    if choice == 0 || !owns { 0 } else if choice == 1 { 1 } else { 2 }
}

/// Back precheck: 0 busy return, 1 confirm discard, 2 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_back_precheck(busy: bool, dirty: bool) -> i64 {
    if busy { 0 } else if dirty { 1 } else { 2 }
}

/// Back resolution: 0 abort, 1 close, 2 clear pane.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_back_resolution(dirty: bool, dialog_true: bool, owns: bool, has_file: bool) -> i64 {
    if (dirty && !dialog_true) || !owns { 0 } else if !has_file { 1 } else { 2 }
}

/// Visible row: 0 skip, 1 yield, 2 yield and recurse.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_visible(show_ignored: bool, ignored: i64, directory: bool, expanded: bool) -> i64 {
    if !show_ignored && ignored == 2 { 0 } else if directory && expanded { 2 } else { 1 }
}

/// Tree chrome bits: 1 checkbox, 2 no-report note, 4 empty center.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_tree_chrome(has_flags: bool, visible_empty: bool) -> i64 {
    let mut bits = 0;
    if has_flags { bits |= 1; }
    if !has_flags && !visible_empty { bits |= 2; }
    if visible_empty { bits |= 4; }
    bits
}

/// Show-ignored checkbox value: only code 2 is true.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_show_ignored_value(code: i64) -> bool { code == 2 }

/// Row subtitle: 0 none, 1 changed, 2 ignored.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_subtitle(changed: bool, ignored_true: bool) -> i64 {
    if changed { 1 } else if ignored_true { 2 } else { 0 }
}

/// Row icon: 0 document, 1 folder open, 2 folder closed.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_icon(directory: bool, expanded: bool) -> i64 {
    if !directory { 0 } else if expanded { 1 } else { 2 }
}

/// Popup action: 0 noop, 1 copy relative, 2 copy absolute, 3 attach.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_popup(owner_eq: bool, value: i64) -> i64 {
    if !owner_eq { 0 } else if value == 0 { 1 } else if value == 2 { 3 } else { 2 }
}

/// Document actions bits: 1 select, 2 edit, 4 save shown, 8 save enabled,
/// 16 review shown, 32 review enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_doc_actions(editing: bool, binary: bool, editable: bool, has_note: bool, busy: bool, review: bool, dirty: bool) -> i64 {
    let mut bits = 0;
    if !editing && !binary { bits |= 1; }
    if !editing && editable && !has_note { bits |= 2; }
    if editing { bits |= 4; }
    if editing && !busy && !review && dirty { bits |= 8; }
    if review { bits |= 16; }
    if review && !busy { bits |= 32; }
    bits
}

/// Attach-lines button: 0 hidden, 1 disabled, 2 enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_attach_lines(editing: bool, show_source: bool, binary: bool, busy: bool, valid: bool, collapsed: bool) -> i64 {
    if editing || !show_source || binary { 0 } else if busy || !valid || collapsed { 1 } else { 2 }
}

/// Document body: 0 audio, 1 binary, 2 markdown, 3 source; plus 4 readonly.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_doc_body(has_audio_client: bool, is_audio: bool, binary: bool, show_source: bool, editing: bool, busy: bool) -> i64 {
    let body = if has_audio_client && is_audio { 0 } else if binary { 1 } else if !show_source { 2 } else { 3 };
    if !editing || busy { body + 4 } else { body }
}

/// Baseline source: 0 recorded, 1 widget, 2 none.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_baseline(has_recorded: bool, has_widget: bool) -> i64 {
    if has_recorded { 0 } else if has_widget { 1 } else { 2 }
}

/// Build root: 0 git, 1 shell, 2 tree, 3 document.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_build_root(git: bool, has_target: bool, has_file: bool) -> i64 {
    if git { 0 } else if !has_target { 1 } else if !has_file { 2 } else { 3 }
}

/// Header bits: 1 close icon, 2 git/refresh shown, 4 enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_header(has_file: bool, busy: bool) -> i64 {
    let mut bits = 0;
    if !has_file { bits |= 3; }
    if !busy { bits |= 4; }
    bits
}

/// Depth padding units, clamped to six levels.
#[flutter_rust_bridge::frb(sync)]
pub fn sf_depth_padding(depth: i64) -> i64 { depth.clamp(0, 6) * 10 }

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes() {
        assert_eq!(sf_layout_mode(false, true), 0);
        assert_eq!(sf_layout_mode(true, true), 1);
        assert_eq!(sf_layout_mode(true, false), 2);
        assert_eq!(sf_quote_code(true, true, true, true), 0);
        assert_eq!(sf_quote_code(true, true, false, false), 2);
        assert_eq!(sf_range_code(true, true, true), 1);
        assert_eq!(sf_range_code(true, true, false), 2);
        assert_eq!(sf_failure_code(false, 0), 9);
        assert_eq!(sf_changed_error(1), 0);
        assert_eq!(sf_changed_error(4), 1);
        assert_eq!(sf_open_action(true, true), 0);
        assert_eq!(sf_lines_gate(true, true, false, false, false), 2);
        assert_eq!(sf_dispatch(true, false), 2);
        assert_eq!(sf_save_error(3), 0);
        assert_eq!(sf_save_error(5), 1);
        assert_eq!(sf_save_error(0), 2);
        assert_eq!(sf_review_choice(2, true), 2);
        assert_eq!(sf_back_resolution(true, false, true, false), 0);
        assert_eq!(sf_visible(false, 2, true, true), 0);
        assert_eq!(sf_visible(true, 2, true, true), 2);
        assert_eq!(sf_tree_chrome(false, false), 2);
        assert_eq!(sf_popup(true, 9), 2);
        assert_eq!(sf_popup(false, 0), 0);
        assert_eq!(sf_doc_body(true, true, true, false, false, false), 4);
        assert_eq!(sf_depth_padding(9), 60);
    }

    #[test]
    fn gates() {
        assert!(sf_needs_quoting(0, 1));
        assert!(!sf_needs_quoting(0, 0));
        assert!(sf_dirty(true, true, false));
        assert!(!sf_dirty(true, true, true));
        assert!(sf_git_next(true, false, true));
        assert!(sf_act_gate(true, false));
        assert!(!sf_show_ignored_value(0));
        assert!(sf_show_ignored_value(2));
    }
}
