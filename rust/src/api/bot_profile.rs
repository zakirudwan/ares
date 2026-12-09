//! Pure decisions from `bot_profile_forms.dart`. Only flags, codes and
//! counts cross the bridge; names, content and image bytes stay in Dart.

/// Avatar colour source: parsed, primary, name hash.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_color_code(parsed_present: bool, key_empty: bool, key_default: bool) -> i64 {
    if parsed_present {
        0
    } else if key_empty || key_default {
        1
    } else {
        2
    }
}

/// CSS colour parse outcome: none, hex, hsl, none.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_parse_code(
    css_null: bool,
    hex_present: bool,
    match_present: bool,
    parts_bad: bool,
) -> i64 {
    if css_null {
        0
    } else if hex_present {
        1
    } else if match_present && !parts_bad {
        2
    } else {
        3
    }
}

/// Appearance: default bot, or mask bit0 stored shape, bit1 stored colour.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_appearance_code(
    is_default: bool,
    custom_true: bool,
    shape_present: bool,
    color_present: bool,
) -> i64 {
    if is_default && !custom_true {
        0
    } else {
        1 + (if shape_present { 1 } else { 0 }) + (if color_present { 2 } else { 0 })
    }
}

/// Shape clipper reclips.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_reclip(shape_diff: bool) -> bool {
    shape_diff
}

/// Face painter repaints.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_repaint(shape_diff: bool, fill_diff: bool) -> bool {
    shape_diff || fill_diff
}

/// Avatar byte count is over the limit.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_too_large(size: i64, max: i64) -> bool {
    size > max
}

/// Decode side clamp: at least 1, at most eight times the edge.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_fit(rounded: i64, edge: i64) -> i64 {
    rounded.clamp(1, edge * 8)
}

/// Picture dimensions are bad.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_dims_bad(width: i64, height: i64) -> bool {
    width <= 0 || height <= 0
}

/// Picker shape is selected.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_shape_selected(same_shape: bool, image_null: bool) -> bool {
    same_shape && image_null
}

/// Advanced edit mask: soul, model, skills, toolsets, mcp.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_advanced_mask(
    soul: bool,
    model: bool,
    skills: bool,
    toolsets: bool,
    mcp: bool,
) -> i64 {
    (if soul { 1 } else { 0 })
        + (if model { 2 } else { 0 })
        + (if skills { 4 } else { 0 })
        + (if toolsets { 8 } else { 0 })
        + (if mcp { 16 } else { 0 })
}

/// Advanced load is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_load_refused(loaded_present: bool, loading: bool) -> bool {
    loaded_present || loading
}

/// Upload result applies.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_upload_applies(mounted: bool, image_present: bool) -> bool {
    mounted && image_present
}

/// Model pair is dirty.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_model_dirty(loaded_present: bool, provider_diff: bool, model_diff: bool) -> bool {
    loaded_present && (provider_diff || model_diff)
}

/// Edit model pair is broken.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_model_broken_edit(dirty: bool, provider_empty: bool, model_empty: bool) -> bool {
    dirty && (provider_empty || model_empty)
}

/// Colour edit: none, remove, set.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_color_edit_code(diff: bool, color_null: bool) -> i64 {
    if !diff {
        0
    } else if color_null {
        1
    } else {
        2
    }
}

/// Image kind is photo.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_image_photo(image_present: bool) -> bool {
    image_present
}

/// Look is custom.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_look_custom(look_non_empty: bool, remove_non_empty: bool) -> bool {
    look_non_empty || remove_non_empty
}

/// Toolsets edit: unchanged, clear pin, explicit list.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_toolsets_code(loaded: bool, differs: bool, on_count: i64, total: i64) -> i64 {
    if !loaded || !differs {
        0
    } else if on_count == total || on_count == 0 {
        1
    } else {
        2
    }
}

/// A loaded section changed.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_section_changed(loaded: bool, differs: bool) -> bool {
    loaded && differs
}

/// Edit submit is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_submit_refused(busy: bool, broken: bool) -> bool {
    busy || broken
}

/// Destructive change mask: remove image, soul, turned off.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_destructive_mask(
    image_changed: bool,
    image_null: bool,
    had_image: bool,
    soul_present: bool,
    loaded: bool,
    off_count: i64,
) -> i64 {
    (if image_changed && image_null && had_image {
        1
    } else {
        0
    }) + (if soul_present { 2 } else { 0 })
        + (if loaded && off_count > 0 { 4 } else { 0 })
}

/// Confirm abort.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_confirm_abort(ok: bool, mounted: bool) -> bool {
    !ok || !mounted
}

/// Soul compose mask: custom, role line, mission line.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_soul_mask(custom_present: bool, title_present: bool, desc_present: bool) -> i64 {
    (if custom_present { 1 } else { 0 })
        + (if title_present { 2 } else { 0 })
        + (if desc_present { 4 } else { 0 })
}

/// Create model pair is broken.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_model_broken_create(provider_empty: bool, model_empty: bool) -> bool {
    provider_empty != model_empty
}

/// Create form is valid.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_create_valid(slug_present: bool, pattern_ok: bool, taken: bool, broken: bool) -> bool {
    slug_present && pattern_ok && !taken && !broken
}

/// Name error: none, invalid, taken.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_name_error_code(typed: bool, slug_empty: bool, pattern_ok: bool, taken: bool) -> i64 {
    if !typed {
        0
    } else if slug_empty || !pattern_ok {
        1
    } else if taken {
        2
    } else {
        3
    }
}

/// Clone item is shown.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_clone_item(is_default: bool, name_default: bool) -> bool {
    !is_default && !name_default
}

/// Save button is enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn bp_save_enabled(valid: bool, busy: bool) -> bool {
    valid && !busy
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bools() {
        assert!(bp_reclip(true));
        assert!(bp_repaint(false, true));
        assert!(bp_too_large(16, 15));
        assert!(!bp_too_large(15, 15));
        assert!(bp_dims_bad(0, 10));
        assert!(bp_shape_selected(true, true));
        assert!(bp_load_refused(false, true));
        assert!(bp_upload_applies(true, true));
        assert!(bp_model_dirty(true, false, true));
        assert!(bp_model_broken_edit(true, true, false));
        assert!(bp_image_photo(true));
        assert!(bp_look_custom(false, true));
        assert!(bp_section_changed(true, true));
        assert!(bp_submit_refused(true, false));
        assert!(bp_confirm_abort(true, false));
        assert!(bp_model_broken_create(true, false));
        assert!(bp_create_valid(true, true, false, false));
        assert!(bp_clone_item(false, false));
        assert!(bp_save_enabled(true, false));
    }

    #[test]
    fn codes() {
        assert_eq!(bp_color_code(true, true, true), 0);
        assert_eq!(bp_color_code(false, false, true), 1);
        assert_eq!(bp_color_code(false, false, false), 2);
        assert_eq!(bp_parse_code(true, true, true, false), 0);
        assert_eq!(bp_parse_code(false, true, false, true), 1);
        assert_eq!(bp_parse_code(false, false, true, false), 2);
        assert_eq!(bp_parse_code(false, false, true, true), 3);
        assert_eq!(bp_appearance_code(true, false, true, true), 0);
        assert_eq!(bp_appearance_code(true, true, true, false), 2);
        assert_eq!(bp_appearance_code(false, false, false, true), 3);
        assert_eq!(bp_fit(0, 256), 1);
        assert_eq!(bp_fit(99999, 256), 2048);
        assert_eq!(bp_fit(300, 256), 300);
        assert_eq!(bp_advanced_mask(true, false, true, false, true), 21);
        assert_eq!(bp_color_edit_code(false, true), 0);
        assert_eq!(bp_color_edit_code(true, true), 1);
        assert_eq!(bp_color_edit_code(true, false), 2);
        assert_eq!(bp_toolsets_code(true, true, 3, 3), 1);
        assert_eq!(bp_toolsets_code(true, true, 1, 3), 2);
        assert_eq!(bp_toolsets_code(false, true, 1, 3), 0);
        assert_eq!(bp_destructive_mask(true, true, true, true, true, 2), 7);
        assert_eq!(bp_destructive_mask(false, true, true, false, true, 0), 0);
        assert_eq!(bp_soul_mask(false, true, true), 6);
        assert_eq!(bp_name_error_code(false, true, false, true), 0);
        assert_eq!(bp_name_error_code(true, false, false, true), 1);
        assert_eq!(bp_name_error_code(true, false, true, true), 2);
        assert_eq!(bp_name_error_code(true, false, true, false), 3);
    }
}
