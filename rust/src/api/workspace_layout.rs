//! Workspace layout decisions.
//!
//! Dart keeps the tab lists, snapshots and the original
//! logic as fallback. Only slot, name, percent, ref and
//! index decisions move.

/// 1 first slot, 2 second slot, 0 a real pane.
#[flutter_rust_bridge::frb(sync)]
pub fn workspace_slot_code(session_id: String, page: String) -> i32 {
    if !session_id.is_empty() {
        return 0;
    }
    match page.as_str() {
        ":choose-first" => 1,
        ":choose-second" => 2,
        _ => 0,
    }
}

/// 1 when a saved-layout name is acceptable, 0 when not,
/// -1 decline non-ASCII so Dart keeps Unicode trim.
#[flutter_rust_bridge::frb(sync)]
pub fn workspace_save_name_code(name: String) -> i32 {
    if !name.is_ascii() {
        return -1;
    }
    i32::from(!name.trim().is_empty() && name.len() <= 64)
}

/// Stored split percent: only 40 and 60 survive, else 50.
/// Dart passes -1 for non-int values.
#[flutter_rust_bridge::frb(sync)]
pub fn workspace_percent_code(percent: i32) -> i32 {
    match percent {
        40 => 40,
        60 => 60,
        _ => 50,
    }
}

/// 1 when a stored pane ref is within bounds. Lengths are
/// UTF-16 code units as Dart counts them.
#[flutter_rust_bridge::frb(sync)]
pub fn workspace_ref_code(id_len: i32, page_len: i32) -> i32 {
    i32::from((id_len > 0 || page_len > 0) && id_len <= 512 && page_len <= 96)
}

/// Tab index after cycling, -1 when there are no tabs.
/// Dart modulo is Euclidean, matching rem_euclid.
#[flutter_rust_bridge::frb(sync)]
pub fn workspace_cycle_index(current: i32, delta: i32, len: i32) -> i32 {
    if len <= 0 {
        return -1;
    }
    (current as i64 + delta as i64).rem_euclid(len as i64) as i32
}

/// Move target index, -1 when the move is out of range.
#[flutter_rust_bridge::frb(sync)]
pub fn workspace_move_target(index: i32, delta: i32, len: i32) -> i32 {
    let target = index as i64 + delta as i64;
    if index < 0 || target < 0 || target >= len as i64 {
        -1
    } else {
        target as i32
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn workspace_layout_matches_dart() {
        assert_eq!(workspace_slot_code("".into(), ":choose-first".into()), 1);
        assert_eq!(workspace_slot_code("".into(), ":choose-second".into()), 2);
        assert_eq!(workspace_slot_code("s1".into(), ":choose-first".into()), 0);
        assert_eq!(workspace_slot_code("".into(), "".into()), 0);
        assert_eq!(workspace_save_name_code("work".into()), 1);
        assert_eq!(workspace_save_name_code("  ".into()), 0);
        assert_eq!(workspace_save_name_code("x".repeat(65)), 0);
        assert_eq!(workspace_save_name_code("café".into()), -1);
        assert_eq!(workspace_percent_code(40), 40);
        assert_eq!(workspace_percent_code(60), 60);
        assert_eq!(workspace_percent_code(55), 50);
        assert_eq!(workspace_percent_code(-1), 50);
        assert_eq!(workspace_ref_code(0, 0), 0);
        assert_eq!(workspace_ref_code(512, 96), 1);
        assert_eq!(workspace_ref_code(513, 0), 0);
        assert_eq!(workspace_ref_code(0, 97), 0);
        assert_eq!(workspace_cycle_index(-1, 1, 3), 0);
        assert_eq!(workspace_cycle_index(0, -1, 3), 2);
        assert_eq!(workspace_cycle_index(0, 1, 0), -1);
        assert_eq!(workspace_move_target(1, 1, 3), 2);
        assert_eq!(workspace_move_target(2, 1, 3), -1);
        assert_eq!(workspace_move_target(-1, 1, 3), -1);
    }
}
