//! Decision plans for `rich_blocks.dart`.
//! Flag/code/count only: diagram, SVG, HTML, directive, table and listing
//! text never crosses; Dart scans characters and computes guarded flags.
//! A plan of -1 (impossible flag combination) declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// 0 rect, 1 diamond, 2 round. HEAD order: rect checked first, so it
    /// wins over diamond; round is the default, bare node included.
    rbl_node_shape(has_rect: bool, has_diamond: bool, has_round: bool) {
        let _ = has_round;
        if has_rect { 0 } else if has_diamond { 1 } else { 2 }
    }
);
plan!(
    /// 0 keep searching arrows, 1 return link.
    rbl_link_accept(prev_space_ok: bool, has_label: bool, rest_space: bool, from_nonempty: bool, to_nonempty: bool) {
        if (has_label || rest_space) && !prev_space_ok { return -1; }
        if (from_nonempty || to_nonempty) && !rest_space { return -1; }
        i64::from(rest_space && from_nonempty && to_nonempty)
    }
);
plan!(
    /// 0 null, 1 arrow inside first token, 2 arrow after spaces.
    rbl_sequence_arrow(token_end: i64, arrow_in_token: bool, arrow_after_spaces: bool) {
        if token_end < 0 { return -1; }
        if arrow_after_spaces && (arrow_in_token || token_end == 0) { return -1; }
        if arrow_in_token { 1 } else if arrow_after_spaces { 2 } else { 0 }
    }
);
plan!(
    /// 0 continue with next mark, 1 return message.
    rbl_sequence_mark(colon_in_token: bool, colon_after_spaces: bool, target_nonempty: bool, message_present: bool, to_nonempty: bool) {
        if colon_in_token && colon_after_spaces { return -1; }
        let colon_found = colon_in_token || colon_after_spaces;
        if target_nonempty && !colon_found { return -1; }
        if message_present && !target_nonempty { return -1; }
        if to_nonempty && !message_present { return -1; }
        i64::from(to_nonempty)
    }
);
plan!(
    /// Phase 0: 0 null, 1 memo lookup. Phase 1: 0 parse Dart,
    /// 1 null, 2 model from decoded.
    rbl_mermaid_phase(phase: i64, source_len: i64, rust_empty: bool, decoded_is_map: bool) {
        if !(0..=1).contains(&phase) || source_len < 0 { return -1; }
        if phase == 0 {
            if rust_empty || decoded_is_map { return -1; }
            return i64::from(source_len <= 16384);
        }
        if source_len > 16384 { return -1; }
        if (rust_empty || decoded_is_map) && source_len < 128 { return -1; }
        if decoded_is_map && rust_empty { return -1; }
        if rust_empty { 1 } else if decoded_is_map { 2 } else { 0 }
    }
);
plan!(
    /// 0 null (line count), 1 sequence, 2 flowchart/graph, 3 null header.
    rbl_mermaid_lines(line_count: i64, header_sequence: bool, header_flowchart: bool, header_graph: bool) {
        if line_count < 0 { return -1; }
        let in_range = (1..=300).contains(&line_count);
        if (header_sequence || header_flowchart || header_graph) && !in_range { return -1; }
        if header_flowchart && header_graph { return -1; }
        if header_sequence && (header_flowchart || header_graph) { return -1; }
        if !in_range { 0 }
        else if header_sequence { 1 }
        else if header_flowchart || header_graph { 2 } else { 3 }
    }
);
plan!(
    /// 0 skip long line, 1 lone node, 2 skip invalid, 3 add edge.
    rbl_flowchart_line(line_len: i64, link_found: bool, lone_found: bool, from_found: bool, to_found: bool) {
        if line_len < 0 { return -1; }
        if (link_found || lone_found) && line_len > 400 { return -1; }
        if lone_found && link_found { return -1; }
        if (from_found || to_found) && !link_found { return -1; }
        if line_len > 400 { 0 }
        else if lone_found { 1 }
        else if link_found && from_found && to_found { 3 } else { 2 }
    }
);
plan!(
    /// 0 TD, 1 LR, 2 RL.
    rbl_direction(has_second_token: bool, is_lr: bool, is_rl: bool) {
        if is_lr && is_rl { return -1; }
        if (is_lr || is_rl) && !has_second_token { return -1; }
        if is_lr { 1 } else if is_rl { 2 } else { 0 }
    }
);
plan!(
    /// 0 refused, 1 add op and recurse, 2 recurse only.
    rbl_svg_walk(refused_tag: bool, attr_refused: bool, allowed_op: bool) {
        if attr_refused && refused_tag { return -1; }
        if allowed_op && (refused_tag || attr_refused) { return -1; }
        if refused_tag || attr_refused { 0 } else if allowed_op { 1 } else { 2 }
    }
);
plan!(
    /// 0 dropped, 1 control, 2 recurse + newline, 3 recurse,
    /// 4 write text, 5 ignore node.
    rbl_html_walk(is_element: bool, is_text: bool, dropped_tag: bool, send_nonempty: bool, block_tag: bool) {
        if is_element && is_text { return -1; }
        if dropped_tag && !is_element { return -1; }
        if send_nonempty && !(is_element && !dropped_tag) { return -1; }
        if block_tag && !(is_element && !dropped_tag && !send_nonempty) { return -1; }
        if dropped_tag { 0 }
        else if send_nonempty { 1 }
        else if block_tag { 2 }
        else if is_element { 3 }
        else if is_text { 4 } else { 5 }
    }
);
plan!(
    /// 0 skip this equals sign, 1 store attr.
    rbl_directive_attr(key_nonempty: bool, at_in_range: bool, quote_ok: bool, close_found: bool) {
        if at_in_range && !key_nonempty { return -1; }
        if quote_ok && !at_in_range { return -1; }
        if close_found && !quote_ok { return -1; }
        i64::from(close_found)
    }
);
plan!(
    /// 0 advance one, 1 add hit and advance past closing brace.
    rbl_directive_hit(name_start_ok: bool, brace_found: bool, body_closed: bool, body_len: i64) {
        if body_len < 0 { return -1; }
        if brace_found && !name_start_ok { return -1; }
        if body_closed && !brace_found { return -1; }
        if body_closed && body_len > 1024 { return -1; }
        if !body_closed && body_len != 0 { return -1; }
        i64::from(body_closed)
    }
);
plan!(
    /// 0 not a separator cell, 1 separator cell.
    rbl_separator_cell(cell_len: i64, leading_colon: bool, trailing_colon: bool, all_dashes: bool) {
        if cell_len < 0 { return -1; }
        if leading_colon && cell_len == 0 { return -1; }
        let after_leading = cell_len - i64::from(leading_colon);
        if trailing_colon && after_leading <= 0 { return -1; }
        let rest = after_leading - i64::from(trailing_colon);
        if all_dashes && rest < 3 { return -1; }
        i64::from(rest >= 3 && all_dashes)
    }
);
plan!(
    /// 0 data list, 1 data listings, 2 single data entry.
    rbl_listings_entries(is_list: bool, is_map: bool, listings_is_list: bool) {
        if is_list && is_map { return -1; }
        if listings_is_list && !(!is_list && is_map) { return -1; }
        if is_list { 0 } else if listings_is_list { 1 } else { 2 }
    }
);
plan!(
    /// 0 null count, 1 rounded count value in Dart.
    rbl_listing_count(has_number: bool, positive: bool, within_99: bool) {
        if positive && !has_number { return -1; }
        if within_99 && !positive { return -1; }
        i64::from(within_99)
    }
);
plan!(
    /// 0 advance one row, 1 start table.
    rbl_table_start(has_pipe: bool, has_next: bool, separator_ok: bool, cells_eq: bool) {
        if separator_ok && !(has_pipe && has_next) { return -1; }
        if cells_eq && !separator_ok { return -1; }
        i64::from(cells_eq)
    }
);
plan!(
    /// 0 skip hit, 1 keep hit.
    rbl_hit_keep(start: i64, cursor: i64, end: i64, text_len: i64) {
        if start < 0 || cursor < 0 || text_len < 0 || end < start { return -1; }
        i64::from(start >= cursor && end <= text_len)
    }
);
plan!(
    /// 0 null, 1 alert type.
    rbl_alert_header(starts_gt: bool, bracket_found: bool, close_found: bool, type_known: bool, rest_space_only: bool) {
        if bracket_found && !starts_gt { return -1; }
        if close_found && !bracket_found { return -1; }
        if type_known && !close_found { return -1; }
        if rest_space_only && !type_known { return -1; }
        i64::from(rest_space_only)
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mermaid_plans() {
        // Truth table (rect, diamond, round): rect wins, round is default.
        assert_eq!(rbl_node_shape(false, false, false), 2);
        assert_eq!(rbl_node_shape(false, false, true), 2);
        assert_eq!(rbl_node_shape(false, true, false), 1);
        assert_eq!(rbl_node_shape(false, true, true), 1);
        assert_eq!(rbl_node_shape(true, false, false), 0);
        assert_eq!(rbl_node_shape(true, false, true), 0);
        assert_eq!(rbl_node_shape(true, true, false), 0);
        assert_eq!(rbl_node_shape(true, true, true), 0);
        assert_eq!(rbl_link_accept(true, true, true, true, true), 1);
        assert_eq!(rbl_sequence_arrow(3, false, true), 2);
        assert_eq!(rbl_sequence_mark(false, true, true, true, true), 1);
        assert_eq!(rbl_mermaid_phase(0, 16385, false, false), 0);
        assert_eq!(rbl_mermaid_phase(1, 127, true, false), -1);
        assert_eq!(rbl_mermaid_phase(1, 128, false, false), 0);
        assert_eq!(rbl_mermaid_lines(300, false, true, false), 2);
        assert_eq!(rbl_mermaid_lines(301, false, false, false), 0);
        assert_eq!(rbl_flowchart_line(401, false, false, false, false), 0);
        assert_eq!(rbl_flowchart_line(10, true, false, true, false), 2);
        assert_eq!(rbl_direction(true, false, true), 2);
    }

    #[test]
    fn render_plans() {
        assert_eq!(rbl_svg_walk(false, true, false), 0);
        assert_eq!(rbl_html_walk(true, false, false, false, true), 2);
        assert_eq!(rbl_html_walk(false, true, false, false, false), 4);
        assert_eq!(rbl_directive_attr(true, true, true, true), 1);
        assert_eq!(rbl_directive_hit(true, true, true, 1024), 1);
        assert_eq!(rbl_directive_hit(true, true, true, 1025), -1);
        assert_eq!(rbl_separator_cell(5, true, true, true), 1);
        assert_eq!(rbl_separator_cell(4, true, true, false), 0);
        assert_eq!(rbl_listings_entries(false, true, true), 1);
        assert_eq!(rbl_listing_count(true, true, false), 0);
        assert_eq!(rbl_table_start(true, true, true, true), 1);
        assert_eq!(rbl_hit_keep(5, 5, 9, 9), 1);
        assert_eq!(rbl_alert_header(true, true, true, true, true), 1);
    }
}
