//! Pure plan decisions from `chat_preview.dart`. Only flags, codes and
//! counts cross; text, urls, selectors, notes and crops stay in Dart.

/// Slice start clamped to [0,total].
#[flutter_rust_bridge::frb(sync)]
pub fn cp_slice_from(start: i64, total: i64) -> i64 {
    start.clamp(0, total.max(0))
}
/// Slice end: start+count clamped to [from,total]; negative count empties.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_slice_end(start: i64, count: i64, from: i64, total: i64) -> i64 {
    start.saturating_add(count).clamp(from, total.max(from))
}
/// Elements taken: cap 60.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_elements_take(total: i64) -> i64 {
    total.clamp(0, 60)
}
/// Element text length: cap 100.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_element_text_len(length: i64) -> i64 {
    length.clamp(0, 100)
}
/// History evict when over cap 40 (new entries only, Dart decides).
#[flutter_rust_bridge::frb(sync)]
pub fn cp_history_evict(length: i64) -> bool {
    length > 40
}
/// History index after append: last position.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_history_index(length: i64) -> i64 {
    (length - 1).max(0)
}
/// Can go back / forward in history.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_history_can(index: i64, length: i64, forward: bool) -> bool {
    if forward { index + 1 < length } else { index > 0 }
}
/// Scroll guard: visible, not annotate/console, exactly one position,
/// direction code 0..3 valid.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_scroll_guard(visible: bool, annotate: bool, console: bool, positions: i64, direction_code: i64) -> bool {
    visible && !annotate && !console && positions == 1 && (0..=3).contains(&direction_code)
}
/// Scroll target in milli-units to keep counts integral: direction
/// 0 up, 1 down, 2 top, 3 bottom; result clamped [0,max].
#[flutter_rust_bridge::frb(sync)]
pub fn cp_scroll_target(direction_code: i64, offset_milli: i64, amount: i64, max_milli: i64) -> i64 {
    let amount_milli = amount.saturating_abs().saturating_mul(1000);
    let pos = match direction_code {
        2 => 0,
        3 => max_milli,
        0 => offset_milli.saturating_sub(amount_milli),
        _ => offset_milli.saturating_add(amount_milli),
    };
    pos.clamp(0, max_milli.max(0))
}
/// Pin can be added: not busy, under cap 10, visible.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_pin_can_add(busy: bool, pins: i64, visible: bool) -> bool {
    !busy && pins < 10 && visible
}
/// Next pin number is monotonic (never reused).
#[flutter_rust_bridge::frb(sync)]
pub fn cp_pin_next(current: i64) -> i64 {
    current.saturating_add(1)
}
/// Console log evict when over cap 50.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_console_evict(length: i64) -> bool {
    length > 50
}
/// Export mode: 0 selected rows, 1 all rows.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_export_mode(selected_picked: i64) -> i64 {
    if selected_picked > 0 { 0 } else { 1 }
}
/// Share callback guard.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_share_guard(mounted: bool, has_release: bool, same_doc: bool, busy: bool, current: bool) -> bool {
    mounted && has_release && same_doc && !busy && current
}
/// Share start guard: 0 unshare, 1 blocked, 2 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_share_action(has_release: bool, has_doc: bool, has_target: bool, busy: bool) -> i64 {
    if has_release {
        0
    } else if !has_doc || !has_target || busy {
        1
    } else {
        2
    }
}
/// Open dialog order code: bit0 origin dialog, bit1 discard-pins dialog.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_open_dialogs(origin_changed: bool, history_nav: bool, has_pins: bool) -> i64 {
    let mut mask = 0;
    if origin_changed && !history_nav {
        mask |= 1;
    }
    if has_pins {
        mask |= 2;
    }
    mask
}
/// Note accepted: dialog accepted and non-empty after trim (Dart trims).
#[flutter_rust_bridge::frb(sync)]
pub fn cp_note_accept(accepted: bool, note_empty: bool) -> bool {
    accepted && !note_empty
}
/// Pane width milli-units: 44% of max clamped [360,650] when preview.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_pane_width_milli(has_preview: bool, max_milli: i64) -> i64 {
    if !has_preview {
        0
    } else {
        (max_milli * 44 / 100).clamp(360_000, 650_000)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn slice_plan() {
        assert_eq!(cp_slice_from(-5, 10), 0);
        assert_eq!(cp_slice_from(20, 10), 10);
        assert_eq!(cp_slice_end(2, -3, 2, 10), 2);
        assert_eq!(cp_slice_end(8, 99, 8, 10), 10);
        assert_eq!(cp_elements_take(100), 60);
        assert_eq!(cp_element_text_len(250), 100);
    }
    #[test]
    fn history_scroll_pin() {
        assert!(cp_history_evict(41));
        assert!(!cp_history_evict(40));
        assert!(cp_history_can(1, 3, true));
        assert!(!cp_scroll_guard(true, true, false, 1, 0));
        assert_eq!(cp_scroll_target(2, 5000, 10, 9000), 0);
        assert_eq!(cp_scroll_target(3, 0, 10, 9000), 9000);
        assert_eq!(cp_scroll_target(1, 8000, 5, 9000), 9000);
        assert!(!cp_pin_can_add(false, 10, true));
        assert!(cp_console_evict(51));
        assert_eq!(cp_export_mode(0), 1);
        assert_eq!(cp_open_dialogs(true, false, true), 3);
    }
}
