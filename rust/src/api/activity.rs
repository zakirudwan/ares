//! Port of `_classify` in `lib/core/utils/activity_feed.dart`.
//!
//! Returns one code per entry; Dart maps the code to the group, status
//! and localized label, so l10n stays in Dart. Codes:
//! 0 recovery failed, 1 waiting input, 2 turn failed, 3 completed,
//! 4 interrupted, 5 stalled, 6 submitted (null status), 7 running.

fn classify_one(status: &str, has_failure: bool, age_ms: i64, stale_ms: i64) -> i32 {
    // A recovery failure outranks the reported status.
    if has_failure {
        return 0;
    }
    match status {
        "waiting_input" => 1,
        "failed" => 2,
        "completed" => 3,
        "interrupted" => 4,
        // Null status is passed as "" (submit written ahead, no answer yet).
        "" | "accepted" | "running" => {
            if age_ms > stale_ms {
                5
            } else if status.is_empty() {
                6
            } else {
                7
            }
        }
        // Unknown status: Dart original decides.
        _ => -1,
    }
}

/// Batch classification for a whole journal snapshot in one FFI call.
/// `statuses` uses the wire value, "" for null.
#[flutter_rust_bridge::frb(sync)]
pub fn classify_activity_batch(
    statuses: Vec<String>,
    has_failure: Vec<bool>,
    ages_ms: Vec<i64>,
    stale_ms: i64,
) -> Vec<i32> {
    statuses
        .iter()
        .enumerate()
        .map(|(i, status)| {
            classify_one(
                status,
                has_failure.get(i).copied().unwrap_or(false),
                ages_ms.get(i).copied().unwrap_or(0),
                stale_ms,
            )
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn golden_classification() {
        let stale = 15 * 60 * 1000;
        // Failure outranks every status.
        assert_eq!(classify_one("completed", true, 0, stale), 0);
        assert_eq!(classify_one("waiting_input", false, 0, stale), 1);
        assert_eq!(classify_one("failed", false, 0, stale), 2);
        assert_eq!(classify_one("completed", false, 0, stale), 3);
        assert_eq!(classify_one("interrupted", false, 0, stale), 4);
        // Stalled only strictly past the budget; negative age stays live.
        assert_eq!(classify_one("running", false, stale + 1, stale), 5);
        assert_eq!(classify_one("accepted", false, stale, stale), 7);
        assert_eq!(classify_one("running", false, -1000, stale), 7);
        assert_eq!(classify_one("", false, 0, stale), 6);
        assert_eq!(classify_one("", false, stale + 1, stale), 5);
        assert_eq!(classify_one("bogus", false, 0, stale), -1);
    }

    #[test]
    fn batch_matches_single() {
        let codes = classify_activity_batch(
            vec!["running".into(), "".into(), "failed".into()],
            vec![false, false, true],
            vec![0, 0, 0],
            1000,
        );
        assert_eq!(codes, vec![7, 6, 0]);
    }
}
