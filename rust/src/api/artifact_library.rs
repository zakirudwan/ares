//! Pure decisions from `artifact_library.dart`. Only flags, codes and counts
//! cross the bridge; text, titles, paths and secrets stay in Dart.

fn markup(c: i64) -> bool {
    c == 0x20 || (0x09..=0x0d).contains(&c) || c == 0xa0 || c == 0x1680
        || (0x2000..=0x200a).contains(&c) || c == 0x2028 || c == 0x2029
        || c == 0x202f || c == 0x205f || c == 0x3000 || c == 0xfeff
}
fn ascii_letter(c: i64) -> bool { (0x61..=0x7a).contains(&c) || (0x41..=0x5a).contains(&c) }

/// Decision code for al_memo_hit.
#[flutter_rust_bridge::frb(sync)]
pub fn al_memo_hit(hit_not_null: bool, scope_eq: bool, content_eq: bool) -> bool { hit_not_null && scope_eq && content_eq }
/// Decision code for al_memo_peek_miss.
#[flutter_rust_bridge::frb(sync)]
pub fn al_memo_peek_miss(hit_null: bool, scope_neq: bool, content_neq: bool) -> bool { hit_null || scope_neq || content_neq }
/// Decision code for al_evict.
#[flutter_rust_bridge::frb(sync)]
pub fn al_evict(len: i64, capacity: i64) -> bool { len > capacity }
/// Decision code for al_head_len.
#[flutter_rust_bridge::frb(sync)]
pub fn al_head_len(len: i64) -> i64 { if len > 16384 { 16384 } else { len } }
/// Decision code for al_ascii_letter.
#[flutter_rust_bridge::frb(sync)]
pub fn al_ascii_letter(c: i64) -> bool { ascii_letter(c) }
/// Decision code for al_tag_name_char.
#[flutter_rust_bridge::frb(sync)]
pub fn al_tag_name_char(c: i64) -> bool { ascii_letter(c) || (0x30..=0x39).contains(&c) || c == 0x2d }
/// Decision code for al_markup_space.
#[flutter_rust_bridge::frb(sync)]
pub fn al_markup_space(c: i64) -> bool { markup(c) }
/// Decision code for al_sanitize_reject.
#[flutter_rust_bridge::frb(sync)]
pub fn al_sanitize_reject(empty: bool, len: i64, has_match: bool) -> bool { empty || len > 16 || !has_match }
/// Decision code for al_prose_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_prose_gate(common: bool) -> bool { common }
/// Decision code for al_word_prose.
#[flutter_rust_bridge::frb(sync)]
pub fn al_word_prose(word_count: i64) -> bool { word_count > 8 }
/// Decision code for al_prose_verdict.
#[flutter_rust_bridge::frb(sync)]
pub fn al_prose_verdict(prose: i64, signals: i64) -> bool { prose >= 2 && signals <= 1 }
/// Decision code for al_matches_bounds.
#[flutter_rust_bridge::frb(sync)]
pub fn al_matches_bounds(at: i64, pat_len: i64, text_len: i64) -> bool { at < 0 || at + pat_len > text_len }
/// Decision code for al_tag_next.
#[flutter_rust_bridge::frb(sync)]
pub fn al_tag_next(c: i64) -> bool { c == 0x3e || markup(c) }
/// Decision code for al_title_clip.
#[flutter_rust_bridge::frb(sync)]
pub fn al_title_clip(len: i64) -> i64 { if len > 80 { 80 } else { len } }
/// Decision code for al_code_head_len.
#[flutter_rust_bridge::frb(sync)]
pub fn al_code_head_len(len: i64) -> i64 { if len > 2000 { 2000 } else { len } }
/// Decision code for al_filename_source.
#[flutter_rust_bridge::frb(sync)]
pub fn al_filename_source(file_ok: bool, decl_ok: bool) -> i64 { if file_ok { 0 } else if decl_ok { 1 } else { 2 } }
/// Decision code for al_detect_kind.
#[flutter_rust_bridge::frb(sync)]
pub fn al_detect_kind(is_html: bool, is_svg: bool, is_non: bool) -> i64 {
    if is_html { 0 } else if is_svg { 1 } else if is_non { 2 } else { 3 }
}
/// Decision code for al_html_substantial.
#[flutter_rust_bridge::frb(sync)]
pub fn al_html_substantial(document: bool, fragment_ok: bool) -> bool { document || fragment_ok }
/// Decision code for al_html_title_source.
#[flutter_rust_bridge::frb(sync)]
pub fn al_html_title_source(title_not_empty: bool, heading_not_empty: bool) -> i64 {
    if title_not_empty { 0 } else if heading_not_empty { 1 } else { 2 }
}
/// Decision code for al_svg_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_svg_gate(len: i64, has_open: bool) -> bool { len >= 2000 && has_open }
/// Decision code for al_code_size_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_code_size_gate(len: i64, lines: i64) -> bool { len < 3000 && lines < 48 }
/// Decision code for al_slug_clip.
#[flutter_rust_bridge::frb(sync)]
pub fn al_slug_clip(len: i64) -> i64 { if len > 48 { 48 } else { len } }
/// Decision code for al_download_clip.
#[flutter_rust_bridge::frb(sync)]
pub fn al_download_clip(len: i64) -> i64 { if len > 60 { 60 } else { len } }
/// Decision code for al_open_fence_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_open_fence_gate(open: i64, from: i64) -> bool { open < from }
/// Decision code for al_open_fence_indent.
#[flutter_rust_bridge::frb(sync)]
pub fn al_open_fence_indent(open: i64, line_start: i64) -> bool { open - line_start > 3 }
/// Decision code for al_open_fence_line.
#[flutter_rust_bridge::frb(sync)]
pub fn al_open_fence_line(line_start: i64, prev_newline: bool) -> bool { line_start > 0 && !prev_newline }
/// Decision code for al_history_dup.
#[flutter_rust_bridge::frb(sync)]
pub fn al_history_dup(not_empty: bool, hash_eq: bool) -> bool { not_empty && hash_eq }
/// Decision code for al_bracket_label_gate.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn al_bracket_label_gate(label_end: i64, text_len: i64, image: bool, label_len: i64, paren_eq: bool) -> bool {
    label_end < text_len && (image || label_len > 0) && label_len <= 200
        && label_end + 1 < text_len && paren_eq
}
/// Decision code for al_bracket_target_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_bracket_target_gate(target_end: i64, target_start: i64, text_len: i64, close_eq: bool) -> bool {
    target_end > target_start && target_end < text_len && close_eq
}
/// Decision code for al_bracket_image_skip.
#[flutter_rust_bridge::frb(sync)]
pub fn al_bracket_image_skip(start: i64, prev_bang: bool) -> bool { start > 0 && prev_bang }
/// Decision code for al_clean_quote_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_clean_quote_gate(len: i64, first_quote: bool, first_eq_last: bool) -> bool {
    len >= 2 && first_quote && first_eq_last
}
/// Decision code for al_kind_code.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn al_kind_code(explicit: bool, package: bool, is_http: bool, file_ext: bool, image_ext: bool) -> i64 {
    if !explicit && package { return -1; }
    if is_http {
        if file_ext { if image_ext { 0 } else { 1 } } else { 2 }
    } else if explicit || file_ext {
        if image_ext { 0 } else { 1 }
    } else { -1 }
}
/// Decision code for al_push_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_push_gate(raw_len: i64) -> bool { raw_len > 2048 }
/// Decision code for al_timestamp_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn al_timestamp_valid(not_null: bool, is_finite: bool) -> bool { not_null && is_finite }
/// Decision code for al_role_code.
#[flutter_rust_bridge::frb(sync)]
pub fn al_role_code(assistant: bool, agent: bool, tool: bool) -> i64 {
    if assistant || agent { 0 } else if tool { 1 } else { 2 }
}
/// Decision code for al_producer_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_producer_gate(producer_match: bool, starts_bfl: bool) -> bool { producer_match || starts_bfl }
/// Decision code for al_tool_prose_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_tool_prose_gate(text_not_empty: bool, producer: bool, terminal: bool) -> bool {
    text_not_empty && (producer || terminal)
}
/// Decision code for al_vision_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn al_vision_gate(name_a: bool, name_b: bool) -> bool { name_a || name_b }
/// Decision code for al_sort_use_id.
#[flutter_rust_bridge::frb(sync)]
pub fn al_sort_use_id(by_time: i64) -> bool { by_time == 0 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(al_memo_hit(true, true, true));
        assert!(!al_memo_hit(true, false, true));
        assert_eq!(al_head_len(20000), 16384);
        assert!(al_markup_space(0x3000));
        assert!(!al_markup_space(0x41));
        assert_eq!(al_kind_code(false, true, true, true, true), -1);
        assert_eq!(al_kind_code(false, false, true, false, false), 2);
        assert_eq!(al_kind_code(true, false, false, false, true), 0);
        assert_eq!(al_detect_kind(false, false, false), 3);
        assert!(al_code_size_gate(10, 10));
    }
    #[test]
    fn bounds() {
        assert!(al_matches_bounds(-1, 3, 10));
        assert!(!al_matches_bounds(0, 3, 10));
        assert_eq!(al_slug_clip(100), 48);
        assert_eq!(al_role_code(false, false, true), 1);
    }
}
