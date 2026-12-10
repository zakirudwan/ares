//! Pure decisions from `imported_theme.dart`. Only flags, codes and counts
//! cross the bridge; names, paths, colours and file bytes stay in Dart.

/// Decision code for it_name_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_name_invalid(empty: bool, len: i64, bad: bool) -> bool {
    empty || len > 255 || bad
}
/// Decision code for it_byte_limit_code.
#[flutter_rust_bridge::frb(sync)]
pub fn it_byte_limit_code(vsix: bool, json: bool) -> i64 {
    if vsix {
        0
    } else if json {
        1
    } else {
        2
    }
}
/// Decision code for it_declared_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_declared_invalid(present: bool, size: i64, limit: i64) -> bool {
    present && (size <= 0 || size > limit)
}
/// Decision code for it_chunk_exceeds.
#[flutter_rust_bridge::frb(sync)]
pub fn it_chunk_exceeds(chunk: i64, cap: i64, have: i64) -> bool {
    chunk > cap - have
}
/// Decision code for it_incomplete.
#[flutter_rust_bridge::frb(sync)]
pub fn it_incomplete(present: bool, have: i64, declared: i64) -> bool {
    present && have != declared
}
/// Decision code for it_parse_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_parse_invalid(empty: bool, len: i64, limit: i64) -> bool {
    empty || len > limit
}
/// Decision code for it_parse_route.
#[flutter_rust_bridge::frb(sync)]
pub fn it_parse_route(vsix: bool) -> i64 {
    if vsix {
        0
    } else {
        1
    }
}
/// Decision code for it_text_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_text_invalid(is_string: bool, empty: bool, len: i64, bad: bool) -> bool {
    !is_string || empty || len > 128 || bad
}
/// Decision code for it_text_empty.
#[flutter_rust_bridge::frb(sync)]
pub fn it_text_empty(trim_empty: bool) -> bool {
    trim_empty
}
/// Decision code for it_themes_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_themes_invalid(is_list: bool, empty: bool, len: i64) -> bool {
    !is_list || empty || len > 32
}
/// Decision code for it_item_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_item_invalid(is_map: bool, path_string: bool) -> bool {
    !is_map || !path_string
}
/// Decision code for it_path_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_path_invalid(safe: bool, json: bool, is_package: bool, added: bool) -> bool {
    !safe || !json || is_package || !added
}
/// Decision code for it_selected_exceeds.
#[flutter_rust_bridge::frb(sync)]
pub fn it_selected_exceeds(total: i64) -> bool {
    total > 8 * 1024 * 1024
}
/// Decision code for it_json_complex.
#[flutter_rust_bridge::frb(sync)]
pub fn it_json_complex(depth: i64, tokens: i64) -> bool {
    !(0..=64).contains(&depth) || tokens > 65536
}
/// Decision code for it_trailing_comma.
#[flutter_rust_bridge::frb(sync)]
pub fn it_trailing_comma(prev: i64, before: i64, prev_comma: bool, before_bad: bool) -> bool {
    prev >= 0 && prev_comma && before >= 0 && !before_bad
}
/// Decision code for it_hex_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_hex_invalid(is_string: bool, len: i64, matched: bool) -> bool {
    !is_string || len > 16 || !matched
}
/// Decision code for it_hex_expand.
#[flutter_rust_bridge::frb(sync)]
pub fn it_hex_expand(len: i64) -> bool {
    len <= 4
}
/// Decision code for it_hex_alpha.
#[flutter_rust_bridge::frb(sync)]
pub fn it_hex_alpha(len: i64) -> bool {
    len == 6
}
/// Decision code for it_contrast_passes.
#[flutter_rust_bridge::frb(sync)]
pub fn it_contrast_passes(fg: f64, bg: f64) -> bool {
    (if fg > bg { fg / bg } else { bg / fg }) >= 4.5
}
/// Decision code for it_accent_step.
#[flutter_rust_bridge::frb(sync)]
pub fn it_accent_step(i: i64) -> bool {
    i < 32
}
/// Decision code for it_colors_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_colors_invalid(is_map: bool) -> bool {
    !is_map
}
/// Decision code for it_hits_empty.
#[flutter_rust_bridge::frb(sync)]
pub fn it_hits_empty(empty: bool) -> bool {
    empty
}
/// Decision code for it_dark_code.
#[flutter_rust_bridge::frb(sync)]
pub fn it_dark_code(light: bool, dark: bool, luminance: f64) -> bool {
    if light {
        false
    } else if dark {
        true
    } else {
        luminance < 0.4
    }
}
/// Decision code for it_take_fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn it_take_fallback(picked_null: bool) -> bool {
    picked_null
}
/// Decision code for it_safe_path_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_safe_path_invalid(empty: bool, len: i64, bad: bool, bad_part: bool) -> bool {
    empty || len > 1024 || bad || bad_part
}
/// Decision code for it_eocd_missing.
#[flutter_rust_bridge::frb(sync)]
pub fn it_eocd_missing(end: i64, earliest: i64) -> bool {
    end < 0 || end < earliest
}
/// Decision code for it_directory_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_directory_invalid(
    count: i64,
    disk: i64,
    dir_disk: i64,
    count2: i64,
    dir_end_ok: bool,
) -> bool {
    count == 0 || count > 1024 || disk != 0 || dir_disk != 0 || count2 != count || !dir_end_ok
}
/// Decision code for it_entry_invalid.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn it_entry_invalid(
    flags_bad: bool,
    method: i64,
    disk_start: i64,
    file_type_ok: bool,
    size: i64,
    total: i64,
    stored_mismatch: bool,
    name_len: i64,
) -> bool {
    flags_bad
        || (method != 0 && method != 8)
        || disk_start != 0
        || !file_type_ok
        || size > 16 * 1024 * 1024
        || total > 64 * 1024 * 1024
        || stored_mismatch
        || name_len == 0
        || name_len > 1024
}
/// Decision code for it_zip_name_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_zip_name_invalid(
    safe: bool,
    duplicate: bool,
    dir: bool,
    type_dir: bool,
    dos_dir: bool,
) -> bool {
    !safe || duplicate || (!dir && (type_dir || dos_dir))
}
/// Decision code for it_local_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn it_local_mismatch(sig_ok: bool, flags_eq: bool, method_eq: bool, name_len_eq: bool) -> bool {
    !sig_ok || !flags_eq || !method_eq || !name_len_eq
}
/// Decision code for it_descriptor_sig.
#[flutter_rust_bridge::frb(sync)]
pub fn it_descriptor_sig(sig: bool) -> i64 {
    if sig {
        4
    } else {
        0
    }
}
/// Decision code for it_descriptor_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn it_descriptor_mismatch(crc_eq: bool, comp_eq: bool, size_eq: bool) -> bool {
    !crc_eq || !comp_eq || !size_eq
}
/// Decision code for it_local_size_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn it_local_size_mismatch(crc_eq: bool, comp_eq: bool, size_eq: bool) -> bool {
    !crc_eq || !comp_eq || !size_eq
}
/// Decision code for it_count_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn it_count_mismatch(pos: i64, end: i64) -> bool {
    pos != end
}
/// Decision code for it_overlap.
#[flutter_rust_bridge::frb(sync)]
pub fn it_overlap(start: i64, prev_end: i64) -> bool {
    start < prev_end
}
/// Decision code for it_zip64.
#[flutter_rust_bridge::frb(sync)]
pub fn it_zip64(kind: i64) -> bool {
    kind == 1
}
/// Decision code for it_part_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_part_invalid(present: bool, size: i64, limit: i64) -> bool {
    !present || size == 0 || size > limit
}
/// Decision code for it_read_route.
#[flutter_rust_bridge::frb(sync)]
pub fn it_read_route(method: i64) -> i64 {
    if method == 0 {
        0
    } else {
        1
    }
}
/// Decision code for it_crc_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn it_crc_mismatch(crc_eq: bool) -> bool {
    !crc_eq
}
/// Decision code for it_inflated_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_inflated_invalid(len: i64, size: i64, crc_eq: bool) -> bool {
    len != size || !crc_eq
}
/// Decision code for it_inflate_exceeds.
#[flutter_rust_bridge::frb(sync)]
pub fn it_inflate_exceeds(chunk: i64, limit: i64, have: i64) -> bool {
    chunk > limit - have
}
/// Decision code for it_library_full.
#[flutter_rust_bridge::frb(sync)]
pub fn it_library_full(len: i64) -> bool {
    len > 48
}
/// Decision code for it_select_unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn it_select_unknown(present: bool, known: bool) -> bool {
    present && !known
}
/// Decision code for it_remove_selected.
#[flutter_rust_bridge::frb(sync)]
pub fn it_remove_selected(is_selected: bool) -> bool {
    is_selected
}
/// Decision code for it_record_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_record_invalid(is_string: bool, len: i64) -> bool {
    !is_string || len > 96 * 1024
}
/// Decision code for it_library_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_library_invalid(version_ok: bool, is_list: bool, len: i64) -> bool {
    !version_ok || !is_list || len > 48
}
/// Decision code for it_entry_record_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_entry_record_invalid(
    id_string: bool,
    id_matched: bool,
    added: bool,
    source_null: bool,
    label_null: bool,
    colors_map: bool,
) -> bool {
    !id_string || !id_matched || !added || source_null || label_null || !colors_map
}
/// Decision code for it_brightness_code.
#[flutter_rust_bridge::frb(sync)]
pub fn it_brightness_code(dark: bool, light: bool) -> i64 {
    if dark {
        0
    } else if light {
        1
    } else {
        2
    }
}
/// Decision code for it_color_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_color_invalid(is_int: bool, value: i64) -> bool {
    !is_int || !(0xff000000..=0xffffffff).contains(&value)
}
/// Decision code for it_selected_invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn it_selected_invalid(present: bool, is_string: bool, known: bool) -> bool {
    present && (!is_string || !known)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn limits_and_routes() {
        assert!(it_name_invalid(false, 256, false));
        assert_eq!(it_byte_limit_code(false, true), 1);
        assert!(it_chunk_exceeds(11, 10, 0));
        assert!(it_dark_code(false, false, 0.39));
        assert!(!it_dark_code(true, false, 0.0));
    }
    #[test]
    fn zip_and_store() {
        assert!(it_overlap(5, 6));
        assert!(it_color_invalid(false, 0));
        assert_eq!(it_brightness_code(false, true), 1);
        assert!(it_contrast_passes(4.5, 1.0));
    }
}
