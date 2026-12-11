//! Pre-flight input plan from `attachment_document_service.dart`.
//!
//! Only flags and counts cross the bridge; bytes, extension, paths and
//! content stay in Dart. This runs on the main isolate in `preview()`
//! only; the worker-isolate parser keeps the original Dart validation.

/// Input plan: 1 = snapshot and parse, 0 = failed preview.
///
/// Mirrors `_validInput`: every limit positive, a supported Office
/// extension (equality flags computed in Dart), non-empty bytes within
/// the compressed-size limit.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ad_input_plan(
    is_docx: bool,
    is_xlsx: bool,
    is_pptx: bool,
    byte_count: i64,
    max_compressed_bytes: i64,
    max_entries: i64,
    max_entry_bytes: i64,
    max_inflated_bytes: i64,
    max_text_characters: i64,
    max_xml_events: i64,
    max_xml_depth: i64,
    max_shared_strings: i64,
    max_sections: i64,
) -> i64 {
    let limits_valid = max_compressed_bytes > 0
        && max_entries > 0
        && max_entry_bytes > 0
        && max_inflated_bytes > 0
        && max_text_characters > 0
        && max_xml_events > 0
        && max_xml_depth > 0
        && max_shared_strings > 0
        && max_sections > 0;
    if limits_valid
        && (is_docx || is_xlsx || is_pptx)
        && byte_count > 0
        && byte_count <= max_compressed_bytes
    {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan(is_docx: bool, is_xlsx: bool, is_pptx: bool, byte_count: i64) -> i64 {
        ad_input_plan(
            is_docx, is_xlsx, is_pptx, byte_count, 100, 10, 10, 10, 10, 10, 10, 10, 10,
        )
    }

    #[test]
    fn accepts_supported_nonempty_within_limit() {
        assert_eq!(plan(true, false, false, 1), 1);
        assert_eq!(plan(false, true, false, 100), 1);
        assert_eq!(plan(false, false, true, 50), 1);
    }

    #[test]
    fn rejects_unsupported_empty_and_oversized() {
        assert_eq!(plan(false, false, false, 50), 0);
        assert_eq!(plan(true, false, false, 0), 0);
        assert_eq!(plan(true, false, false, 101), 0);
    }

    #[test]
    fn rejects_any_nonpositive_limit() {
        for bad in 0..9 {
            let mut limits = [100i64, 10, 10, 10, 10, 10, 10, 10, 10];
            limits[bad] = 0;
            assert_eq!(
                ad_input_plan(
                    true, false, false, 1, limits[0], limits[1], limits[2], limits[3],
                    limits[4], limits[5], limits[6], limits[7], limits[8],
                ),
                0
            );
            limits[bad] = -1;
            assert_eq!(
                ad_input_plan(
                    true, false, false, 1, limits[0], limits[1], limits[2], limits[3],
                    limits[4], limits[5], limits[6], limits[7], limits[8],
                ),
                0
            );
        }
    }
}

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// 0 write whole, 1 write to remaining then throw limit,
    /// 2 write to remaining-1 (surrogate boundary) then throw.
    adoc_limited_add(value_len: i64, remaining: i64, surrogate_at_boundary: bool) {
        if value_len < 0 || remaining < 0 { return -1; }
        if surrogate_at_boundary && !(value_len > remaining && remaining > 0) {
            return -1;
        }
        if value_len <= remaining { 0 }
        else if surrogate_at_boundary { 2 } else { 1 }
    }
);
plan!(
    /// Mask: 1 push row cells, 2 tab before cell, 4 tc reset (and cell
    /// increment when a row is present), 8 paragraph newline,
    /// 16 run tab, 32 run break newline.
    adoc_word_start(is_tr: bool, is_tc: bool, row_cells_nonempty: bool, last_cell_positive: bool, is_p_in_tc: bool, cell_para_positive: bool, in_run_tab: bool, in_run_break: bool) {
        let kinds = i64::from(is_tr) + i64::from(is_tc) + i64::from(is_p_in_tc);
        if kinds > 1 { return -1; }
        if in_run_tab && in_run_break { return -1; }
        if (in_run_tab || in_run_break) && kinds == 1 { return -1; }
        if row_cells_nonempty && !is_tc { return -1; }
        if last_cell_positive && !row_cells_nonempty { return -1; }
        if cell_para_positive && !is_p_in_tc { return -1; }
        i64::from(is_tr)
            | i64::from(is_tc && row_cells_nonempty && last_cell_positive) << 1
            | i64::from(is_tc) << 2
            | i64::from(is_p_in_tc && cell_para_positive) << 3
            | i64::from(in_run_tab) << 4
            | i64::from(in_run_break) << 5
    }
);
plan!(
    /// Mode 0 null, 1 external, 2 internal, 3 other. Type class
    /// 0 unsupported sheet, 1 worksheet/shared/slide, 2 other.
    /// 0 ignore, 1 throw invalid, 2 external return, 3 throw mode,
    /// 4 retain type, 5 resolve and store, 6 ignore other type.
    adoc_relationship_entry(is_relationship: bool, id_ok: bool, type_nonnull: bool, target_nonnull: bool, mode_code: i64, type_class: i64) {
        if !(0..=3).contains(&mode_code) || !(0..=2).contains(&type_class) { return -1; }
        if id_ok && !is_relationship { return -1; }
        if (type_nonnull || target_nonnull) && !(is_relationship && id_ok) { return -1; }
        let valid = is_relationship && id_ok && type_nonnull && target_nonnull;
        if mode_code != 0 && !valid { return -1; }
        if type_class != 2 && !(valid && (mode_code == 0 || mode_code == 2)) {
            return -1;
        }
        if !is_relationship { 0 }
        else if !valid { 1 }
        else if mode_code == 1 { 2 }
        else if mode_code == 3 { 3 }
        else if type_class == 0 { 4 }
        else if type_class == 1 { 5 } else { 6 }
    }
);
plan!(
    /// 0 throw not internal, 1 relative segments, 2 absolute segments.
    adoc_resolve_part(has_scheme: bool, has_authority: bool, has_query: bool, has_fragment: bool, has_backslash: bool, absolute: bool) {
        let bad = [has_scheme, has_authority, has_query, has_fragment, has_backslash];
        if bad.iter().filter(|flag| **flag).count() > 1 { return -1; }
        if absolute && bad.iter().any(|flag| *flag) { return -1; }
        if bad.iter().any(|flag| *flag) { 0 } else if absolute { 2 } else { 1 }
    }
);
plan!(
    /// Segment 0 empty/dot, 1 dot-dot, 2 normal. 0 skip, 1 throw escapes,
    /// 2 pop, 3 throw invalid name, 4 add segment.
    adoc_part_segment(segment_code: i64, segments_empty: bool, segment_bad: bool) {
        if !(0..=2).contains(&segment_code) { return -1; }
        if segments_empty && segment_code != 1 { return -1; }
        if segment_bad && segment_code != 2 { return -1; }
        match segment_code {
            0 => 0,
            1 => if segments_empty { 1 } else { 2 },
            _ => if segment_bad { 3 } else { 4 },
        }
    }
);
plan!(
    /// 0 ignore, 1 throw too many, 2 throw missing name, 3 add sheet.
    adoc_workbook_sheet(is_sheet: bool, sheets_len: i64, max_sections: i64, name_nonnull: bool) {
        if sheets_len < 0 { return -1; }
        if name_nonnull && !(is_sheet && sheets_len < max_sections) { return -1; }
        if !is_sheet { 0 }
        else if sheets_len >= max_sections { 1 }
        else if !name_nonnull { 2 } else { 3 }
    }
);
plan!(
    /// 0 skip unsupported sheet, 1 throw duplicate, 2 read sheet.
    adoc_sheet_route(has_rel: bool, unsupported_type: bool, seen_added: bool) {
        if unsupported_type && !has_rel { return -1; }
        if seen_added && unsupported_type { return -1; }
        if unsupported_type { 0 } else if seen_added { 2 } else { 1 }
    }
);
plan!(
    /// Type 0 inlineStr, 1 shared, 2 other. 0 inline, 1 shared index,
    /// 2 raw value, 3 throw index.
    adoc_cell_text(type_code: i64, index_valid: bool) {
        if !(0..=2).contains(&type_code) { return -1; }
        if index_valid && type_code != 1 { return -1; }
        match type_code {
            0 => 0,
            1 => if index_valid { 1 } else { 3 },
            _ => 2,
        }
    }
);
plan!(
    /// 0 ignore, 1 throw nested, 2 throw coordinate, 3 start row.
    adoc_sheet_row(is_row: bool, in_row: bool, number_valid: bool) {
        if in_row && !is_row { return -1; }
        if number_valid && !(is_row && !in_row) { return -1; }
        if !is_row { 0 }
        else if in_row { 1 }
        else if !number_valid { 2 } else { 3 }
    }
);
plan!(
    /// 0 ignore, 1 throw outside/nested, 2 throw coordinate, 3 start cell.
    adoc_sheet_cell(is_c: bool, in_row: bool, has_cell: bool, next_valid: bool) {
        if (in_row || has_cell) && !is_c { return -1; }
        if next_valid && !(is_c && in_row && !has_cell) { return -1; }
        if !is_c { 0 }
        else if !in_row || has_cell { 1 }
        else if !next_valid { 2 } else { 3 }
    }
);
plan!(
    /// 0 suppressed return false, 1 push alternative true,
    /// 2 suppress branch false, 3 select branch true, 4 other true.
    adoc_compat_start(suppressed: bool, is_alt_content: bool, is_branch_child: bool, already_selected: bool, supported: bool) {
        if (is_alt_content || is_branch_child) && suppressed { return -1; }
        if is_alt_content && is_branch_child { return -1; }
        if (already_selected || supported) && !is_branch_child { return -1; }
        if suppressed { 0 }
        else if is_alt_content { 1 }
        else if is_branch_child {
            if already_selected || !supported { 2 } else { 3 }
        } else { 4 }
    }
);
plan!(
    /// Mask: 1 return true, 2 clear suppressed, 4 pop alternative.
    adoc_compat_end(suppressed: bool, identical_suppressed: bool, alternatives_nonempty: bool, identical_last: bool) {
        if identical_suppressed && !suppressed { return -1; }
        if alternatives_nonempty && suppressed { return -1; }
        if identical_last && !alternatives_nonempty { return -1; }
        if suppressed {
            i64::from(identical_suppressed) << 1
        } else {
            1 | i64::from(identical_last) << 2
        }
    }
);
plan!(
    /// 0 throw unsupported/oversized directory, 1 continue to entries.
    adoc_zip_directory(nonzero_disk: bool, count: i64, count_mismatch: bool, max_entries: i64, dir_size_sentinel: bool, dir_sentinel: bool, dir_end_eq: bool) {
        if !(0..=65535).contains(&count) || max_entries < 0 { return -1; }
        let bad = [nonzero_disk, count_mismatch, dir_size_sentinel, dir_sentinel];
        if bad.iter().filter(|flag| **flag).count() > 1 { return -1; }
        let count_bad = count == 0xffff || count > max_entries;
        if (dir_size_sentinel || dir_sentinel) && count_bad { return -1; }
        if dir_end_eq && (bad.iter().any(|flag| *flag) || count_bad) { return -1; }
        i64::from(!bad.iter().any(|flag| *flag) && !count_bad && dir_end_eq)
    }
);
plan!(
    /// 0 throw unsupported/oversized entry, 1 continue declared total.
    adoc_zip_entry_header(flags: i64, method: i64, disk_start_nonzero: bool, symlink: bool, size: i64, max_entry: i64, compressed: i64, max_compressed: i64, name_len: i64) {
        if !(0..=65535).contains(&flags) || !(0..=65535).contains(&method) { return -1; }
        if !(0..=4294967295).contains(&size) || !(0..=4294967295).contains(&compressed) {
            return -1;
        }
        if !(0..=65535).contains(&name_len) || max_entry < 0 || max_compressed < 0 {
            return -1;
        }
        let flags_ok = flags & !0x080e == 0;
        let method_ok = method == 0 || method == 8;
        if (disk_start_nonzero || symlink) && !(flags_ok && method_ok) { return -1; }
        if disk_start_nonzero && symlink { return -1; }
        let bad = !flags_ok
            || !method_ok
            || disk_start_nonzero
            || symlink
            || size > max_entry
            || compressed > max_compressed
            || (method == 0 && compressed != size)
            || !(1..=1024).contains(&name_len);
        i64::from(!bad)
    }
);
plan!(
    /// 0 throw invalid/duplicate name, 1 throw inconsistent local header,
    /// 2 continue content range.
    adoc_zip_name_local(name_bad: bool, duplicate: bool, local_sig_ok: bool, local_flags_eq: bool, local_method_eq: bool, local_name_len_eq: bool) {
        if duplicate && name_bad { return -1; }
        let name_ok = !name_bad && !duplicate;
        if (local_sig_ok || local_flags_eq || local_method_eq || local_name_len_eq) && !name_ok {
            return -1;
        }
        if local_flags_eq && !local_sig_ok { return -1; }
        if local_method_eq && !local_flags_eq { return -1; }
        if local_name_len_eq && !local_method_eq { return -1; }
        if !name_ok { 0 }
        else if local_sig_ok && local_flags_eq && local_method_eq && local_name_len_eq { 2 }
        else { 1 }
    }
);
plan!(
    /// 0 throw inconsistent sizes, 1 store part.
    adoc_zip_local_sizes(has_data_descriptor: bool, crc_eq: bool, compressed_eq: bool, size_eq: bool) {
        if (crc_eq || compressed_eq || size_eq) && has_data_descriptor { return -1; }
        if compressed_eq && !crc_eq { return -1; }
        if size_eq && !compressed_eq { return -1; }
        i64::from(has_data_descriptor || size_eq)
    }
);
plan!(
    /// 0 throw missing, 1 stored sink add, 2 inflate chunked.
    adoc_read_part(has_part: bool, path_ends_slash: bool, method: i64) {
        if !has_part || path_ends_slash {
            if method != 0 { return -1; }
            return 0;
        }
        if method != 0 && method != 8 { return -1; }
        if method == 0 { 1 } else { 2 }
    }
);
plan!(
    /// 0 throw integrity, 1 accept and add inflated length.
    adoc_read_integrity(sink_len: i64, part_size: i64, crc_eq: bool) {
        if sink_len < 0 || part_size < 0 { return -1; }
        if crc_eq && sink_len != part_size { return -1; }
        i64::from(sink_len == part_size && crc_eq)
    }
);
plan!(
    /// 0 throw complexity, 1 throw root, else 2+mask:
    /// mask 1 onStart, 2 self-closing end/onEnd, 4 push stack.
    adoc_walk_start(stack_len: i64, max_depth: i64, attr_count: i64, attr_unique: i64, rooted: bool, root_ok: bool, compat_accepts: bool, self_closing: bool) {
        if stack_len < 0 || attr_count < 0 || attr_unique < 0 || attr_unique > attr_count {
            return -1;
        }
        let complexity_bad =
            stack_len >= max_depth || attr_count > 128 || attr_unique != attr_count;
        if root_ok && (rooted || complexity_bad) { return -1; }
        let root_bad = !rooted && !root_ok;
        if compat_accepts && (complexity_bad || root_bad) { return -1; }
        if complexity_bad { return 0; }
        if root_bad { return 1; }
        let mask = i64::from(compat_accepts)
            | i64::from(self_closing) << 1
            | i64::from(!self_closing) << 2;
        2 + mask
    }
);

#[cfg(test)]
mod tests_adoc {
    use super::*;

    #[test]
    fn text_word_relationship() {
        assert_eq!(adoc_limited_add(5, 3, true), 2);
        assert_eq!(adoc_limited_add(3, 3, true), -1);
        assert_eq!(adoc_word_start(false, true, true, true, false, false, false, false), 6);
        assert_eq!(adoc_relationship_entry(true, true, true, true, 1, 2), 2);
        assert_eq!(adoc_relationship_entry(true, true, true, true, 0, 0), 4);
        assert_eq!(adoc_resolve_part(false, false, true, false, false, false), 0);
        assert_eq!(adoc_part_segment(1, true, false), 1);
        assert_eq!(adoc_workbook_sheet(true, 2, 2, false), 1);
        assert_eq!(adoc_sheet_route(false, false, false), 1);
        assert_eq!(adoc_cell_text(1, false), 3);
        assert_eq!(adoc_sheet_row(true, false, true), 3);
        assert_eq!(adoc_sheet_cell(true, true, false, true), 3);
    }

    #[test]
    fn compat_zip_walk() {
        assert_eq!(adoc_compat_start(false, false, true, false, true), 3);
        assert_eq!(adoc_compat_end(false, false, true, true), 5);
        assert_eq!(adoc_zip_directory(false, 3, false, 10, false, false, true), 1);
        assert_eq!(adoc_zip_directory(false, 65535, false, 70000, false, false, false), 0);
        assert_eq!(adoc_zip_entry_header(0x080e, 8, false, false, 5, 10, 5, 10, 1024), 1);
        assert_eq!(adoc_zip_entry_header(0x080f, 8, false, false, 5, 10, 5, 10, 1), 0);
        assert_eq!(adoc_zip_name_local(false, false, true, true, true, true), 2);
        assert_eq!(adoc_zip_local_sizes(true, false, false, false), 1);
        assert_eq!(adoc_read_part(true, false, 8), 2);
        assert_eq!(adoc_read_integrity(5, 5, true), 1);
        assert_eq!(adoc_walk_start(0, 64, 128, 128, false, true, true, false), 7);
        assert_eq!(adoc_walk_start(64, 64, 0, 0, true, false, false, false), 0);
    }
}
