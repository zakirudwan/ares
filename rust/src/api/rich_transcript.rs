//! Pure decisions from `rich_transcript.dart`. Only flags, codes and counts
//! cross the bridge; text, paths, hashes and secrets stay in Dart.

/// Decision code for rt_single_prose.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_single_prose(len: i64, is_prose: bool) -> bool { len == 1 && is_prose }
/// Decision code for rt_widgets_fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_widgets_fallback(len: i64) -> bool { len == 0 }
/// Decision code for rt_prose_skip.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_prose_skip(trim_empty: bool) -> bool { trim_empty }
/// Decision code for rt_piece_route.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_piece_route(is_prose: bool, is_rich: bool) -> i64 { if is_prose { 0 } else if is_rich { 1 } else { 2 } }
/// Decision code for rt_fence_route.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_fence_route(detection: bool, clean_code: i64) -> i64 { if detection { 0 } else { clean_code } }
/// Decision code for rt_model_shown.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_model_shown(not_null: bool) -> bool { not_null }
/// Decision code for rt_svg_draw_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_svg_draw_gate(len: i64) -> bool { len <= 32768 }
/// Decision code for rt_listing_shown.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_listing_shown(count: i64) -> bool { count > 0 }
/// Decision code for rt_directive_route.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_directive_route(preview: bool, scope_null: bool, shows: bool) -> i64 { if preview { 0 } else if scope_null || !shows { 1 } else { 2 } }
/// Decision code for rt_alert_label.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_alert_label(note: bool, tip: bool, important: bool, warning: bool, caution: bool) -> i64 { if note { 0 } else if tip { 1 } else if important { 2 } else if warning { 3 } else if caution { 4 } else { 5 } }
/// Decision code for rt_table_empty.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_empty(empty: bool) -> bool { empty }
/// Decision code for rt_table_available_code.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_available_code(bounded: bool) -> i64 { if bounded { 0 } else { 1 } }
/// Decision code for rt_table_cell_longer.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_cell_longer(i: i64, row_len: i64, cell_len: i64, longest: i64) -> bool { i < row_len && cell_len > longest }
/// Decision code for rt_table_col_code.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_col_code(longest: i64) -> i64 { if longest > 40 { 0 } else { 1 } }
/// Decision code for rt_table_spread.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_spread(natural: f64, available: f64) -> bool { natural < available }
/// Decision code for rt_table_overflow.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_overflow(total: f64, available: f64) -> bool { total > available + 0.5 }
/// Decision code for rt_table_resize_shown.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_resize_shown(header: bool, index: i64, headers_len: i64) -> bool { header && index < headers_len - 1 }
/// Decision code for rt_table_sign.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_table_sign(rtl: bool) -> i64 { if rtl { -1 } else { 1 } }
/// Decision code for rt_diagram_code.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_diagram_code(sequence: bool) -> i64 { if sequence { 0 } else { 1 } }
/// Decision code for rt_field_shown.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_field_shown(not_null: bool) -> bool { not_null }
/// Decision code for rt_svg_op.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_svg_op(rect: bool, circle: bool, line: bool, text: bool) -> i64 { if rect { 0 } else if circle { 1 } else if line { 2 } else if text { 3 } else { 4 } }
/// Decision code for rt_page_inline.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_page_inline(len: i64) -> bool { len <= 8192 }
/// Decision code for rt_page_hit_ready.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_page_hit_ready(hit: bool) -> bool { hit }
/// Decision code for rt_parse_ready.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_parse_ready(ready: bool) -> bool { ready }
/// Decision code for rt_read_page_route.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_read_page_route(ready: bool, parsing: bool) -> i64 { if ready { 0 } else if parsing { 2 } else { 1 } }
/// Decision code for rt_cached_page.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_cached_page(revision_eq: bool) -> bool { revision_eq }
/// Decision code for rt_sync_needed.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_sync_needed(corpus_neq: bool, code_neq: bool, slug_neq: bool) -> bool { corpus_neq || code_neq || slug_neq }
/// Decision code for rt_pinned_found.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_pinned_found(pinned: i64) -> bool { pinned >= 0 }
/// Decision code for rt_step_index.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_step_index(index: i64, delta: i64, len: i64) -> i64 { if len <= 0 { 0 } else { (index + delta).clamp(0, len - 1) } }
/// Decision code for rt_pin_after_step.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_pin_after_step(hash_eq_current: bool) -> bool { !hash_eq_current }
/// Decision code for rt_slug_match.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_slug_match(eq: bool) -> bool { eq }
/// Decision code for rt_load_append.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_load_append(any_hash_eq: bool) -> bool { !any_hash_eq }
/// Decision code for rt_initial_index.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_initial_index(match_index: i64, len: i64) -> i64 { if match_index < 0 { len - 1 } else { match_index } }
/// Decision code for rt_too_large.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_too_large(len: i64) -> bool { len > 32768 }
/// Decision code for rt_html_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_html_gate(too_large: bool, is_html: bool) -> bool { !too_large && is_html }
/// Decision code for rt_svg_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_svg_gate(too_large: bool, is_svg: bool) -> bool { !too_large && is_svg }
/// Decision code for rt_source_fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_source_fallback(hash_eq: bool) -> bool { hash_eq }
/// Decision code for rt_prev_enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_prev_enabled(index: i64) -> bool { index != 0 }
/// Decision code for rt_next_enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_next_enabled(index: i64, len: i64) -> bool { index != len - 1 }
/// Decision code for rt_too_long_shown.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_too_long_shown(too_large: bool, source: bool) -> bool { too_large && !source }
/// Decision code for rt_body_route.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_body_route(source: bool, html_null: bool, svg_null: bool) -> i64 { if source || (html_null && svg_null) { 0 } else if !html_null { 1 } else { 2 } }
/// Decision code for rt_status_code.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_status_code(sent: bool, undelivered: bool, throttled: bool, too_long: bool, no_gesture: bool) -> i64 { if sent { 0 } else if undelivered { 1 } else if throttled { 2 } else if too_long { 3 } else if no_gesture { 4 } else { 5 } }
/// Decision code for rt_load_refused.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_load_refused(reader_null: bool, html_ok: bool) -> bool { reader_null || !html_ok }
/// Decision code for rt_missing.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_missing(document_null: bool) -> bool { document_null }
/// Decision code for rt_send_rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_send_rejected(accepted: bool) -> bool { !accepted }
/// Decision code for rt_deliver_missing.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_deliver_missing(deliver_null: bool) -> bool { deliver_null }
/// Decision code for rt_label_code.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_label_code(empty: bool) -> i64 { if empty { 0 } else { 1 } }
/// Decision code for rt_image_output_used.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_image_output_used(source_null: bool, output_not_null: bool) -> bool { source_null && output_not_null }
/// Decision code for rt_inspect_head_len.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_inspect_head_len(len: i64) -> i64 { if len > 2048 { 2048 } else { len } }
/// Decision code for rt_image_reject.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_image_reject(path_null: bool, has_scheme: bool) -> bool { path_null || has_scheme }
/// Decision code for rt_ext_bounds.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_ext_bounds(dot: i64, ext_len: i64, end: i64) -> bool { dot + 1 + ext_len <= end }
/// Decision code for rt_match_bounds.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_match_bounds(at: i64, lower_len: i64, text_len: i64) -> bool { at < 0 || at + lower_len > text_len }
/// Decision code for rt_lower_fold.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_lower_fold(c: i64) -> i64 { if (0x41..=0x5a).contains(&c) { c | 0x20 } else { c } }
/// Decision code for rt_screenshot_join.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_screenshot_join(ends: bool, at: i64, text_len: i64, space: bool, path_match: bool) -> bool { ends && at + 6 <= text_len && space && path_match }
/// Decision code for rt_token_break.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_token_break(start: i64, at: i64) -> bool { start == at }
/// Decision code for rt_found.
#[flutter_rust_bridge::frb(sync)]
pub fn rt_found(index: i64) -> bool { index >= 0 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn routes() {
        assert!(rt_single_prose(1, true)); assert!(!rt_single_prose(2, true));
        assert_eq!(rt_fence_route(true, 2), 0); assert_eq!(rt_fence_route(false, 2), 2);
        assert_eq!(rt_directive_route(false, true, true), 1); assert_eq!(rt_directive_route(false, false, true), 2);
        assert_eq!(rt_alert_label(false,false,false,true,false), 3); assert_eq!(rt_alert_label(false,false,false,false,false), 5);
        assert!(rt_table_overflow(100.6, 100.0)); assert!(!rt_table_overflow(100.5, 100.0));
        assert!(rt_page_inline(8192)); assert!(!rt_page_inline(8193));
        assert_eq!(rt_read_page_route(false,false),1); assert_eq!(rt_read_page_route(false,true),2);
        assert_eq!(rt_step_index(0,-1,3),0); assert_eq!(rt_step_index(2,1,3),2);
        assert_eq!(rt_initial_index(-1,3),2); assert_eq!(rt_body_route(false,true,false),2);
        assert_eq!(rt_status_code(false,false,true,false,false),2);
        assert_eq!(rt_inspect_head_len(3000),2048); assert_eq!(rt_lower_fold(0x41),0x61); assert_eq!(rt_lower_fold(0x61),0x61);
        assert!(rt_screenshot_join(true,10,16,true,true)); assert!(!rt_screenshot_join(true,11,16,true,true));
    }
    #[test]
    fn gates() {
        assert!(rt_too_large(32769)); assert!(!rt_html_gate(true,true)); assert!(rt_svg_gate(false,true));
        assert!(rt_load_refused(true,false)); assert!(!rt_load_refused(false,true));
        assert!(rt_ext_bounds(1,3,5)); assert!(!rt_ext_bounds(1,3,4));
        assert!(rt_match_bounds(-1,3,10)); assert!(!rt_match_bounds(7,3,10));
    }
}
