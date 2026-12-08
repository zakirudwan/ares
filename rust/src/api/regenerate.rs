//! Regenerate (retry) submit-parameter and target plans.
//!
//! Dart keeps the gateway RPC, the history rows, and the original
//! builders as fallback. Only the parameter-shape decision and the
//! newest-user-row selection move.

/// Plan for truncateSubmitParams as a code: 0 means no params at
/// all, otherwise a bitmask (1 confirm_truncate, 2 ordinal present,
/// 4 row id present, 8 confirm_empty_truncate). Ordinal -1 means
/// absent; row id presence is explicit because any i64 is valid.
/// Mirrors Dart: a negative ordinal counts as absent, and
/// confirm_empty_truncate only rides an ordinal-0 cut.
#[flutter_rust_bridge::frb(sync)]
pub fn regenerate_truncate_plan(ordinal: i32, has_row_id: bool) -> i32 {
    let has_ordinal = ordinal >= 0;
    if !has_ordinal && !has_row_id {
        return 0;
    }
    let mut plan = 1;
    if has_ordinal {
        plan |= 2;
    }
    if has_row_id {
        plan |= 4;
    }
    if ordinal == 0 {
        plan |= 8;
    }
    plan
}

/// Newest persisted user row selection: given per-row flags
/// (1 is a map with role user, 2 display_kind present, 4 row_id
/// is an int), returns the index of the newest qualifying row and
/// its ordinal among qualifying rows, or an empty vec when none
/// qualify. Mirrors the Dart loop exactly.
#[flutter_rust_bridge::frb(sync)]
pub fn regenerate_newest_user_row(flags: Vec<i32>) -> Vec<i32> {
    let mut newest: i32 = -1;
    let mut ordinal: i32 = -1;
    for (i, flag) in flags.iter().enumerate() {
        if flag & 1 == 0 || flag & 2 != 0 || flag & 4 == 0 {
            continue;
        }
        newest = i as i32;
        ordinal += 1;
    }
    if newest < 0 {
        return Vec::new();
    }
    vec![newest, ordinal]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn regenerate_plans_match_dart() {
        assert_eq!(regenerate_truncate_plan(-1, false), 0);
        assert_eq!(regenerate_truncate_plan(-5, false), 0);
        assert_eq!(regenerate_truncate_plan(0, false), 1 | 2 | 8);
        assert_eq!(regenerate_truncate_plan(3, false), 1 | 2);
        assert_eq!(regenerate_truncate_plan(-1, true), 1 | 4);
        assert_eq!(regenerate_truncate_plan(0, true), 1 | 2 | 4 | 8);
        assert_eq!(regenerate_truncate_plan(2, true), 1 | 2 | 4);
        assert_eq!(regenerate_newest_user_row(vec![]), Vec::<i32>::new());
        assert_eq!(regenerate_newest_user_row(vec![0, 2, 4]), Vec::<i32>::new());
        // user+row, assistant, user+display+row, user+row
        assert_eq!(regenerate_newest_user_row(vec![5, 4, 7, 5]), vec![3, 1]);
        assert_eq!(regenerate_newest_user_row(vec![5]), vec![0, 0]);
        assert_eq!(regenerate_newest_user_row(vec![1, 5, 1]), vec![1, 0]);
    }
}
