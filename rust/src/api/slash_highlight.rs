//! Pure decisions from `slash_command_highlight.dart`. Only flags, codes and
//! counts cross the bridge; names, descriptions, regexes and geometry stay
//! in Dart (equality, emptiness and UTF-16 offsets are computed there).

/// Token parse end: gap start, or text length when no gap (-1).
#[flutter_rust_bridge::frb(sync)]
pub fn slh_token_end(gap_start: i64, text_len: i64) -> i64 {
    if gap_start < 0 { text_len } else { gap_start }
}

/// Token parse valid: slash present, name non-empty, no inner slash.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_token_valid(slash_at_start: bool, name_empty: bool, name_has_slash: bool) -> bool {
    slash_at_start && !name_empty && !name_has_slash
}

/// Token equality over start/end/name flags.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_token_eq(start_eq: bool, end_eq: bool, name_eq: bool) -> bool {
    start_eq && end_eq && name_eq
}

/// Alias flag: lowercased typed differs from canonical (computed in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn slh_is_alias(lower_eq: bool) -> bool { !lower_eq }

/// Lookup insert: 0 skip (first wins), 1 insert.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_lookup_insert(already_present: bool) -> i64 { if already_present { 0 } else { 1 } }

/// Alias entry: 0 skip, 1 store (last wins).
#[flutter_rust_bridge::frb(sync)]
pub fn slh_alias_entry(alias_empty: bool, target_empty: bool) -> i64 {
    if alias_empty || target_empty { 0 } else { 1 }
}

/// Canon entry: 0 skip, 1 include.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_canon_entry(canon_is_map: bool, key_is_string: bool, value_is_string: bool) -> i64 {
    if canon_is_map && key_is_string && value_is_string { 1 } else { 0 }
}

/// Lookup cache: 0 build, 1 reuse.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_lookup_cache(cache_hit: bool) -> i64 { if cache_hit { 1 } else { 0 } }

/// Lookup empty flag from entry count.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_lookup_empty(by_name_count: i64) -> bool { by_name_count == 0 }

/// Resolve source: 0 null, 1 direct, 2 via alias (incl. empty-name fallback).
#[flutter_rust_bridge::frb(sync)]
pub fn slh_resolve_source(
    key_empty: bool,
    direct_hit: bool,
    alias_target_hit: bool,
    empty_name_hit: bool,
) -> i64 {
    if key_empty {
        0
    } else if direct_hit {
        1
    } else if alias_target_hit || empty_name_hit {
        2
    } else {
        0
    }
}

/// Token cache: 0 reparse, 1 reuse (identical text flag from Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn slh_token_cache(identical_text: bool) -> i64 { if identical_text { 1 } else { 0 } }

/// Highlight precheck: 0 null, 1 call resolver.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_highlight_precheck(token_present: bool, resolver_present: bool) -> i64 {
    if token_present && resolver_present { 1 } else { 0 }
}

/// Highlight result: 0 null, 1 highlight.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_highlight_result(info_present: bool) -> i64 { if info_present { 1 } else { 0 } }

/// Span mode mask: bit0 custom span, bit1 use composing.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_span_mode(match_present: bool, with_composing: bool, composing_valid: bool) -> i64 {
    if !match_present {
        0
    } else if with_composing && composing_valid {
        3
    } else {
        1
    }
}

/// Segment style: 0 skip, 1 plain, 2 accent, 3 underline, 4 accent+underline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn slh_segment_style(
    from: i64,
    to: i64,
    token_start: i64,
    token_end: i64,
    comp_present: bool,
    comp_start: i64,
    comp_end: i64,
) -> i64 {
    if from >= to {
        return 0;
    }
    let accent = from >= token_start && to <= token_end;
    let underline = comp_present && from >= comp_start && to <= comp_end;
    match (accent, underline) {
        (true, true) => 4,
        (true, false) => 2,
        (false, true) => 3,
        (false, false) => 1,
    }
}

/// Argument hint shown when no usage clause and a hint exists.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_card_hint(describes_usage: bool, hint_present: bool) -> bool {
    !describes_usage && hint_present
}

/// Card body: 0 description, 1 loading, 2 no description.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_card_body(desc_empty: bool, details_pending: bool) -> i64 {
    if !desc_empty {
        0
    } else if details_pending {
        1
    } else {
        2
    }
}

/// Card rows mask: bit0 alias, bit1 hint, bit2 note.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_card_rows(is_alias: bool, hint_shown: bool, note_present: bool) -> i64 {
    (is_alias as i64) | ((hint_shown as i64) << 1) | ((note_present as i64) << 2)
}

/// Did-update mask: bit0 reattach, bit1 hide.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_did_update(
    controller_changed: bool,
    focus_changed: bool,
    refresh_changed: bool,
    scope_changed: bool,
    suppressed: bool,
) -> i64 {
    let reattach = controller_changed || focus_changed || refresh_changed;
    let hide = scope_changed || suppressed;
    (reattach as i64) | ((hide as i64) << 1)
}

/// Init token callback gate: mounted and token present.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_init_token(mounted: bool, token_present: bool) -> bool { mounted && token_present }

/// Value change: 0 ignore, 1 edit, 2 selection.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_value_change(text_changed: bool, selection_changed: bool) -> i64 {
    if text_changed {
        1
    } else if selection_changed {
        2
    } else {
        0
    }
}

/// Caret plan: 0 hide+reset latch, 1 idle, 2 show.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn slh_caret_plan(
    token_present: bool,
    collapsed: bool,
    base_offset: i64,
    token_start: i64,
    token_end: i64,
    pointer_active: bool,
    visible: bool,
    escape_latch: bool,
    has_focus: bool,
) -> i64 {
    let touching =
        token_present && collapsed && base_offset >= token_start && base_offset <= token_end;
    if !touching {
        return 0;
    }
    if pointer_active || visible || escape_latch {
        return 1;
    }
    if base_offset < token_end && has_focus { 2 } else { 1 }
}

/// Focus plan: 0 hide, 1 keep.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_focus_plan(has_focus: bool) -> i64 { if has_focus { 1 } else { 0 } }

/// Refresh plan mask: bit0 rebuild field; bits1-2 card action
/// (0 none, 1 hide, 2 setState).
#[flutter_rust_bridge::frb(sync)]
pub fn slh_refresh_plan(
    editable_present: bool,
    editable_mounted: bool,
    visible: bool,
    highlight_eq_shown: bool,
) -> i64 {
    let rebuild = editable_present && editable_mounted;
    let action = if !visible {
        0
    } else if !highlight_eq_shown {
        1
    } else {
        2
    };
    (rebuild as i64) | (action << 1)
}

/// Schedule plan: 0 now, 1 post-frame.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_schedule_plan(phase_persistent: bool) -> i64 { if phase_persistent { 1 } else { 0 } }

/// Key plan: 0 ignored, 1 handled+latch+hide.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_key_plan(visible: bool, is_key_down: bool, is_escape: bool) -> i64 {
    if visible && is_key_down && is_escape { 1 } else { 0 }
}

/// Pointer down: 0 clear pending, 1 ignore, 2 record pending.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_pointer_down(down_present: bool, is_mouse: bool, primary_button: bool) -> i64 {
    if down_present {
        0
    } else if is_mouse && !primary_button {
        1
    } else {
        2
    }
}

/// Pointer up tap gate.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_pointer_tap(
    down_present: bool,
    pointer_eq: bool,
    within_slop: bool,
    within_longpress: bool,
) -> bool {
    down_present && pointer_eq && within_slop && within_longpress
}

/// Token-at precheck: 0 null, 1 hit-test.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_token_at_precheck(
    suppressed: bool,
    match_present: bool,
    editable_present: bool,
    attached: bool,
) -> i64 {
    if !suppressed && match_present && editable_present && attached { 1 } else { 0 }
}

/// Tap plan: 0 ignore, 1 show.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_tap_plan(
    mounted: bool,
    suppressed: bool,
    token_current: bool,
    selection_collapsed: bool,
    was_visible: bool,
) -> i64 {
    if mounted && !suppressed && token_current && selection_collapsed && !was_visible {
        1
    } else {
        0
    }
}

/// Show plan: 0 no, 1 show+timer, 2 show without timer.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_show_plan(
    mounted: bool,
    suppressed: bool,
    offset_present: bool,
    accessible_navigation: bool,
) -> i64 {
    if !mounted || suppressed || !offset_present {
        0
    } else if accessible_navigation {
        2
    } else {
        1
    }
}

/// Hide plan: 0 cancel only, 1 apply now, 2 defer post-frame.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_hide_plan(visible: bool, phase_persistent: bool) -> i64 {
    if !visible {
        0
    } else if phase_persistent {
        2
    } else {
        1
    }
}

/// Route plan: 0 no-op, 1 add route, 2 remove route.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_route_plan(routed: bool, want_route: bool) -> i64 {
    match (routed, want_route) {
        (false, true) => 1,
        (true, false) => 2,
        _ => 0,
    }
}

/// Global pointer plan: 0 ignore, 1 hide.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_global_pointer(is_pointer_down: bool) -> i64 { if is_pointer_down { 1 } else { 0 } }

/// Anchor offset precheck: 0 null, 1 compute.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_anchor_precheck(
    editable_present: bool,
    attached: bool,
    anchor_is_box: bool,
    anchor_has_size: bool,
    boxes_empty: bool,
) -> i64 {
    if editable_present && attached && anchor_is_box && anchor_has_size && !boxes_empty {
        1
    } else {
        0
    }
}

/// Editable cache: 0 search, 1 reuse.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_editable_cache(cached_present: bool, cached_mounted: bool, controller_eq: bool) -> i64 {
    if cached_present && cached_mounted && controller_eq { 1 } else { 0 }
}

/// Overlay plan mask: bit0 show card, bit1 fallback style.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_overlay_plan(
    shown_present: bool,
    match_present: bool,
    token_eq_shown: bool,
    style_present: bool,
) -> i64 {
    if !(shown_present && match_present && token_eq_shown) {
        return 0;
    }
    1 | if style_present { 0 } else { 2 }
}

/// Chat gate precheck: 0 null, 1 proceed, 2 must check executable.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_chat_gate_precheck(local_hit: bool, available: bool) -> i64 {
    if local_hit {
        1
    } else if !available {
        0
    } else {
        2
    }
}

/// Details pending for the synthetic info path.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_details_pending(
    available: bool,
    catalog_present: bool,
    catalog_unavailable: bool,
) -> bool {
    available && !catalog_present && !catalog_unavailable
}

/// Known-info use: 0 synthetic, 1 known.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_known_use(known_present: bool) -> i64 { if known_present { 1 } else { 0 } }

/// Token callback on edit/init: token present.
#[flutter_rust_bridge::frb(sync)]
pub fn slh_token_callback(token_present: bool) -> bool { token_present }

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes() {
        assert_eq!(slh_token_end(-1, 9), 9);
        assert_eq!(slh_token_end(4, 9), 4);
        assert_eq!(slh_resolve_source(false, false, false, true), 2);
        assert_eq!(slh_resolve_source(true, true, true, true), 0);
        assert_eq!(slh_span_mode(true, true, true), 3);
        assert_eq!(slh_span_mode(false, true, true), 0);
        assert_eq!(slh_segment_style(0, 3, 0, 5, true, 0, 9), 4);
        assert_eq!(slh_segment_style(3, 3, 0, 5, false, 0, 0), 0);
        assert_eq!(slh_card_body(true, true), 1);
        assert_eq!(slh_card_rows(true, false, true), 5);
        assert_eq!(slh_did_update(true, false, false, false, true), 3);
        assert_eq!(slh_caret_plan(true, true, 5, 0, 5, false, false, false, true), 1);
        assert_eq!(slh_caret_plan(true, true, 4, 0, 5, false, false, false, true), 2);
        assert_eq!(slh_caret_plan(true, true, 6, 0, 5, false, false, false, true), 0);
        assert_eq!(slh_refresh_plan(true, true, true, false), 3);
        assert_eq!(slh_pointer_down(true, false, false), 0);
        assert_eq!(slh_show_plan(true, false, true, true), 2);
        assert_eq!(slh_hide_plan(true, true), 2);
        assert_eq!(slh_route_plan(true, false), 2);
        assert_eq!(slh_overlay_plan(true, true, true, false), 3);
        assert_eq!(slh_chat_gate_precheck(false, true), 2);
        assert_eq!(slh_chat_gate_precheck(false, false), 0);
    }

    #[test]
    fn gates() {
        assert!(slh_token_valid(true, false, false));
        assert!(!slh_token_valid(true, false, true));
        assert!(slh_is_alias(false));
        assert!(slh_lookup_empty(0));
        assert!(slh_card_hint(false, true));
        assert!(!slh_card_hint(true, true));
        assert!(slh_pointer_tap(true, true, true, true));
        assert!(slh_details_pending(true, false, false));
        assert!(!slh_details_pending(true, true, false));
    }
}
