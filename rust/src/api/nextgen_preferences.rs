//! NextGen preferences decisions from
//! `lib/nextgen/nextgen_preferences.dart`.
//!
//! SharedPreferences storage, keys and list contents stay Dart; Dart
//! computes equality and keeps the original expression as fallback.

/// pushRecentModel plan: indexes of stored recents kept after prepending
/// the new key, in original order, total (new key included) capped at 6.
/// `same_as_key[i]` is Dart's `recent[i] == key`; duplicates of other
/// keys are kept (no dedup), matching the Dart `where` + `take(6)`.
#[flutter_rust_bridge::frb(sync)]
pub fn ngp_recent_push_plan(same_as_key: Vec<bool>) -> Vec<i64> {
    let mut kept = Vec::new();
    for (i, same) in same_as_key.iter().enumerate() {
        if kept.len() >= 5 {
            break;
        }
        if !same {
            kept.push(i as i64);
        }
    }
    kept
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ngp_recent_push() {
        assert_eq!(ngp_recent_push_plan(vec![]), Vec::<i64>::new());
        assert_eq!(ngp_recent_push_plan(vec![false, true, false]), vec![0, 2]);
        // duplicates of other keys kept; cap is 5 old + new key = 6 total
        assert_eq!(ngp_recent_push_plan(vec![false; 9]), vec![0, 1, 2, 3, 4]);
        assert_eq!(
            ngp_recent_push_plan(vec![true, true, false, false, false, false, false, false]),
            vec![2, 3, 4, 5, 6]
        );
    }
}
