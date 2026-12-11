//! Pure decisions from `core/widgets/received_recovery_inspector.dart`.
//! Only flags/codes/counts cross; identity objects, the pins map, text,
//! l10n, enums, type checks, casts, report parsing, storage, geometry,
//! Navigator and callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn rri_pin_evict_code(pins_count: i64, max_pins: i64) -> i64 {
    // Evict exactly one oldest pin, only when count exceeds the cap.
    if pins_count > max_pins { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_expanded_code(pin_is_missing: bool, pinned_expanded: bool) -> i64 {
    if !pin_is_missing && pinned_expanded { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_item_kind_code(
    is_tool_group: bool,
    is_reasoning: bool,
    is_attachment: bool,
) -> i64 {
    // Dispatch priority: tool, reasoning, attachment, else message (cast in Dart).
    if is_tool_group {
        0
    } else if is_reasoning {
        1
    } else if is_attachment {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_message_kind_code(report_is_null: bool) -> i64 {
    if report_is_null { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_provenance_code(is_map: bool, role_is_user: bool) -> i64 {
    if is_map && role_is_user { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_outcome_code(outcome_index: i64) -> i64 {
    // Dart maps null=-1, completed=0, failed=1, unknown=2. Identity.
    outcome_index
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_header_code(verbose: bool, outcome_is_null: bool) -> i64 {
    if !verbose {
        0
    } else if outcome_is_null {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_item_count_code(items_count: i64) -> i64 {
    items_count + 1
}
#[flutter_rust_bridge::frb(sync)]
pub fn rri_row_kind_code(index: i64) -> i64 {
    if index == 0 { 0 } else { 1 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn received_recovery_inspector_match_dart() {
        assert_eq!(rri_pin_evict_code(100, 100), 0);
        assert_eq!(rri_pin_evict_code(101, 100), 1);
        assert_eq!(rri_pin_evict_code(0, 100), 0);
        assert_eq!(rri_expanded_code(true, false), 0);
        assert_eq!(rri_expanded_code(true, true), 0);
        assert_eq!(rri_expanded_code(false, false), 0);
        assert_eq!(rri_expanded_code(false, true), 1);
        assert_eq!(rri_item_kind_code(true, true, true), 0);
        assert_eq!(rri_item_kind_code(false, true, true), 1);
        assert_eq!(rri_item_kind_code(false, false, true), 2);
        assert_eq!(rri_item_kind_code(false, false, false), 3);
        assert_eq!(rri_message_kind_code(true), 0);
        assert_eq!(rri_message_kind_code(false), 1);
        assert_eq!(rri_provenance_code(true, true), 1);
        assert_eq!(rri_provenance_code(true, false), 0);
        assert_eq!(rri_provenance_code(false, true), 0);
        for i in -1..=2 {
            assert_eq!(rri_outcome_code(i), i);
        }
        assert_eq!(rri_header_code(false, true), 0);
        assert_eq!(rri_header_code(false, false), 0);
        assert_eq!(rri_header_code(true, true), 1);
        assert_eq!(rri_header_code(true, false), 2);
        assert_eq!(rri_item_count_code(0), 1);
        assert_eq!(rri_item_count_code(5), 6);
        assert_eq!(rri_row_kind_code(0), 0);
        assert_eq!(rri_row_kind_code(1), 1);
        assert_eq!(rri_row_kind_code(9), 1);
    }
}
