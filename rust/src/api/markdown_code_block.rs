//! Pure decisions from `core/widgets/markdown_code_block.dart`.
//! Only flags/codes/counts cross; code/language/text/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mcb_fence_language_char_code(code_unit: i64) -> i64 {
    if (0x61..=0x7a).contains(&code_unit)
        || (0x41..=0x5a).contains(&code_unit)
        || (0x30..=0x39).contains(&code_unit)
        || code_unit == 0x5f
        || code_unit == 0x2b
        || code_unit == 0x2d
    {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_language_present_code(has_language: bool, is_empty: bool) -> i64 {
    if has_language && !is_empty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_segment_before_code(start: i64, cursor: i64) -> i64 {
    if start > cursor { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_tail_code(cursor: i64, content_length: i64, open_tail: bool, has_open: bool) -> i64 {
    if cursor >= content_length {
        0
    } else if open_tail && has_open {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_open_fence_head_code(
    at: i64,
    from: i64,
    indent_count: i64,
    line_start: i64,
    prev_is_newline: bool,
) -> i64 {
    if at >= from && indent_count <= 3 && (line_start == 0 || prev_is_newline) {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_open_fence_newline_code(at_end: bool, next_is_newline: bool) -> i64 {
    if !at_end && next_is_newline { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_parse_code_code(has_language: bool, code_length: i64) -> i64 {
    if has_language && code_length <= 60000 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_reparse_code(code_changed: bool, language_changed: bool) -> i64 {
    if code_changed || language_changed { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_span_text_code(has_nodes: bool) -> i64 { if has_nodes { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_selectable_code(selectable: bool) -> i64 { if selectable { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_body_code(wrap: bool) -> i64 { if wrap { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_wrap_toggle_code(wrap: bool) -> i64 { if wrap { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_copy_control_code(show_copy_label: bool) -> i64 {
    if show_copy_label { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mcb_language_label_code(has_language: bool) -> i64 {
    if has_language { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn markdown_code_block_match_dart() {
        for c in [0x61, 0x7a, 0x41, 0x5a, 0x30, 0x39, 0x5f, 0x2b, 0x2d] {
            assert_eq!(mcb_fence_language_char_code(c), 1);
        }
        for c in [0x60, 0x7b, 0x40, 0x5b, 0x2f, 0x3a, 0xe9, 0xd83d, 0x20] {
            assert_eq!(mcb_fence_language_char_code(c), 0);
        }
        // Empty language becomes null at fences; null stays null.
        assert_eq!(mcb_language_present_code(true, false), 1);
        assert_eq!(mcb_language_present_code(true, true), 0);
        assert_eq!(mcb_language_present_code(false, true), 0);
        assert_eq!(mcb_segment_before_code(5, 5), 0);
        assert_eq!(mcb_segment_before_code(6, 5), 1);
        // open_tail gate wins over has_open; no tail at/past end.
        assert_eq!(mcb_tail_code(10, 10, true, true), 0);
        assert_eq!(mcb_tail_code(11, 10, true, true), 0);
        assert_eq!(mcb_tail_code(0, 10, true, true), 2);
        assert_eq!(mcb_tail_code(0, 10, false, true), 1);
        assert_eq!(mcb_tail_code(0, 10, true, false), 1);
        // Indent exactly 3 passes, 4 rejects; line_start 0 needs no newline.
        assert_eq!(mcb_open_fence_head_code(3, 0, 3, 0, false), 1);
        assert_eq!(mcb_open_fence_head_code(4, 0, 4, 0, false), 0);
        assert_eq!(mcb_open_fence_head_code(5, 0, 0, 5, true), 1);
        assert_eq!(mcb_open_fence_head_code(5, 0, 0, 5, false), 0);
        assert_eq!(mcb_open_fence_head_code(2, 3, 0, 2, true), 0);
        assert_eq!(mcb_open_fence_newline_code(false, true), 1);
        assert_eq!(mcb_open_fence_newline_code(true, true), 0);
        assert_eq!(mcb_open_fence_newline_code(false, false), 0);
        // Exactly 60000 parses; empty-string language is non-null in Dart.
        assert_eq!(mcb_parse_code_code(true, 60000), 1);
        assert_eq!(mcb_parse_code_code(true, 60001), 0);
        assert_eq!(mcb_parse_code_code(false, 0), 0);
        assert_eq!(mcb_reparse_code(true, false), 1);
        assert_eq!(mcb_reparse_code(false, true), 1);
        assert_eq!(mcb_reparse_code(false, false), 0);
        // Empty node list is non-null: children mode, not plain text.
        assert_eq!(mcb_span_text_code(true), 1);
        assert_eq!(mcb_span_text_code(false), 0);
        assert_eq!(mcb_selectable_code(true), 1);
        assert_eq!(mcb_selectable_code(false), 0);
        assert_eq!(mcb_body_code(true), 1);
        assert_eq!(mcb_body_code(false), 0);
        assert_eq!(mcb_wrap_toggle_code(true), 1);
        assert_eq!(mcb_wrap_toggle_code(false), 0);
        assert_eq!(mcb_copy_control_code(true), 1);
        assert_eq!(mcb_copy_control_code(false), 0);
        // Empty-string language shows as empty label, not 'code'.
        assert_eq!(mcb_language_label_code(true), 1);
        assert_eq!(mcb_language_label_code(false), 0);
    }
}
