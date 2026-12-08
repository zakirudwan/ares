//! Notification tap routing and large-paste detection plans.
//!
//! Dart keeps saved connections, text editing values, and the
//! original logic as fallback. Only the decision plans move.

/// Dart `NotificationTapResolution.resolve` plan: outcome code
/// (0 open, 1 connection missing, 2 no connection) and connection
/// index, or a single -1 declining to Dart on non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn notification_tap_plan(
    connection_id: Option<String>,
    ids: Vec<String>,
    last_connection_id: Option<String>,
) -> Vec<i32> {
    let ascii = connection_id.as_deref().is_none_or(|s| s.is_ascii())
        && last_connection_id.as_deref().is_none_or(|s| s.is_ascii())
        && ids.iter().all(|s| s.is_ascii());
    if !ascii {
        return vec![-1];
    }
    if let Some(id) = connection_id.as_deref().filter(|s| !s.is_empty()) {
        return match ids.iter().position(|saved| saved == id) {
            Some(index) => vec![0, index as i32],
            None => vec![1, -1],
        };
    }
    let preferred = last_connection_id
        .as_deref()
        .and_then(|last| ids.iter().position(|saved| saved == last));
    match preferred.or(if ids.len() == 1 { Some(0) } else { None }) {
        Some(index) => vec![0, index as i32],
        None => vec![2, -1],
    }
}

/// Dart `LargePasteEdit.detect` plan: inserted UTF-16 length, -1
/// for no large paste, -2 declining to Dart on malformed ranges
/// whose original behavior must be preserved exactly.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn large_paste_plan(
    old_composing_collapsed: bool,
    new_composing_collapsed: bool,
    selection_valid: bool,
    selection_start: i32,
    selection_end: i32,
    old_length: i32,
    new_length: i32,
    prefix_matches: bool,
    suffix_matches: bool,
    new_selection_collapsed: bool,
    new_extent_offset: i32,
) -> i32 {
    if selection_start < 0 || selection_start > selection_end {
        return -2;
    }
    if !old_composing_collapsed || !new_composing_collapsed {
        return -1;
    }
    if !selection_valid || selection_end > old_length {
        return -1;
    }
    let prefix_length = selection_start;
    let suffix_length = old_length - selection_end;
    let length = new_length - prefix_length - suffix_length;
    if length <= 3000
        || !prefix_matches
        || !suffix_matches
        || !new_selection_collapsed
        || new_extent_offset != prefix_length + length
    {
        return -1;
    }
    length
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ids() -> Vec<String> {
        vec!["a".into(), "b".into()]
    }

    #[test]
    fn tap_plan_matches_dart() {
        assert_eq!(
            notification_tap_plan(Some("b".into()), ids(), None),
            vec![0, 1]
        );
        assert_eq!(
            notification_tap_plan(Some("gone".into()), ids(), Some("a".into())),
            vec![1, -1]
        );
        assert_eq!(
            notification_tap_plan(None, ids(), Some("b".into())),
            vec![0, 1]
        );
        assert_eq!(notification_tap_plan(Some("".into()), ids(), None), vec![2, -1]);
        assert_eq!(
            notification_tap_plan(None, vec!["only".into()], None),
            vec![0, 0]
        );
        assert_eq!(
            notification_tap_plan(Some("á".into()), ids(), None),
            vec![-1]
        );
    }

    #[test]
    fn paste_plan_matches_dart() {
        // old "hello", selection at 5, insert 3001 chars.
        assert_eq!(
            large_paste_plan(true, true, true, 5, 5, 5, 3006, true, true, true, 3006),
            3001
        );
        // Exactly at threshold: no paste.
        assert_eq!(
            large_paste_plan(true, true, true, 5, 5, 5, 3005, true, true, true, 3005),
            -1
        );
        // Composing, prefix mismatch, wrong extent.
        assert_eq!(
            large_paste_plan(false, true, true, 5, 5, 5, 3006, true, true, true, 3006),
            -1
        );
        assert_eq!(
            large_paste_plan(true, true, true, 5, 5, 5, 3006, false, true, true, 3006),
            -1
        );
        assert_eq!(
            large_paste_plan(true, true, true, 5, 5, 5, 3006, true, true, true, 3005),
            -1
        );
        assert_eq!(
            large_paste_plan(true, true, true, -1, 5, 5, 3006, true, true, true, 3006),
            -2
        );
    }

    #[test]
    fn speed_codes_match_dart() {
        assert_eq!(speed_band_code(None), 0);
        assert_eq!(speed_band_code(Some(-1.0)), 1);
        assert_eq!(speed_band_code(Some(4.9)), 1);
        assert_eq!(speed_band_code(Some(5.0)), 2);
        assert_eq!(speed_band_code(Some(15.0)), 3);
        assert_eq!(speed_band_code(Some(40.0)), 4);
        assert_eq!(speed_band_code(Some(f64::NAN)), 4);
        assert_eq!(generation_rate_format_code(None), 0);
        assert_eq!(generation_rate_format_code(Some(9999.9)), 2);
        assert_eq!(generation_rate_format_code(Some(10000.0)), 1);
        assert_eq!(generation_rate_format_code(Some(f64::INFINITY)), -1);
    }
}

/// Dart `speedBand` code: 0 not reported (null rate), 1 very
/// slow, 2 slow, 3 fast, 4 very fast. A NaN rate bands as very
/// fast and negative rates as very slow, matching Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn speed_band_code(rate: Option<f64>) -> i32 {
    let Some(rate) = rate else {
        return 0;
    };
    if rate < 5.0 {
        1
    } else if rate < 15.0 {
        2
    } else if rate < 40.0 {
        3
    } else {
        4
    }
}

/// Dart `generationRateLabel` format plan: 0 null rate,
/// 1 exponential, 2 fixed one decimal, -1 declines non-finite
/// rates so Dart formats them exactly as before.
#[flutter_rust_bridge::frb(sync)]
pub fn generation_rate_format_code(rate: Option<f64>) -> i32 {
    let Some(rate) = rate else {
        return 0;
    };
    if !rate.is_finite() {
        -1
    } else if rate >= 10000.0 {
        1
    } else {
        2
    }
}
