//! Chat asset ordering/merge and gateway UI projection source plans.
//!
//! Session, asset and recovery objects stay in Dart.

/// Row indices newest first, ties by id ascending. Non-ASCII ids or
/// NaN timestamps decline [-1] for Dart compareTo semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_asset_order_plan(ids: Vec<String>, timestamps: Vec<f64>) -> Vec<i32> {
    if ids.len() != timestamps.len()
        || ids.iter().any(|id| !id.is_ascii())
        || timestamps.iter().any(|t| t.is_nan())
    {
        return vec![-1];
    }
    let mut order: Vec<usize> = (0..ids.len()).collect();
    order.sort_by(|a, b| {
        timestamps[*b]
            .partial_cmp(&timestamps[*a])
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| ids[*a].cmp(&ids[*b]))
    });
    order.iter().map(|i| *i as i32).collect()
}

/// Merge plan: newest code (0 this, 1 other; other only when strictly
/// newer), suggested filename source (1 newest, 0 older), rebuild flag.
/// Rebuild only when the older suggested name fills a missing newest one.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_asset_merge_plan(
    this_timestamp: f64,
    other_timestamp: f64,
    this_has_suggested: bool,
    other_has_suggested: bool,
) -> Vec<i32> {
    if this_timestamp.is_nan() || other_timestamp.is_nan() {
        return vec![-1];
    }
    let newest_other = other_timestamp > this_timestamp;
    let newest_has = if newest_other {
        other_has_suggested
    } else {
        this_has_suggested
    };
    let older_has = if newest_other {
        this_has_suggested
    } else {
        other_has_suggested
    };
    let rebuild = !newest_has && older_has;
    vec![
        i32::from(newest_other),
        i32::from(newest_has || !older_has),
        i32::from(rebuild),
    ]
}

/// Projection source: 0 snapshot, 1 terminal result, 2 live events.
/// Received-at is kept only when the live id matches the chosen id.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_projection_plan(
    has_snapshot: bool,
    has_terminal: bool,
    live_id_matches: bool,
) -> Vec<i32> {
    let source = if has_snapshot {
        0
    } else if has_terminal {
        1
    } else {
        2
    };
    vec![source, i32::from(live_id_matches)]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn asset_order_and_merge_match_dart() {
        assert_eq!(
            chat_asset_order_plan(
                vec!["b".into(), "a".into(), "c".into()],
                vec![5.0, 5.0, 9.0]
            ),
            vec![2, 1, 0]
        );
        assert_eq!(
            chat_asset_order_plan(vec!["é".into()], vec![1.0]),
            vec![-1]
        );
        // Equal timestamps keep this; older suggested name forces rebuild.
        assert_eq!(chat_asset_merge_plan(5.0, 5.0, false, true), vec![0, 0, 1]);
        assert_eq!(chat_asset_merge_plan(5.0, 6.0, true, true), vec![1, 1, 0]);
        assert_eq!(chat_asset_merge_plan(f64::NAN, 1.0, true, true), vec![-1]);
    }

    #[test]
    fn projection_source_matches_dart() {
        assert_eq!(gateway_projection_plan(true, true, false), vec![0, 0]);
        assert_eq!(gateway_projection_plan(false, true, true), vec![1, 1]);
        assert_eq!(gateway_projection_plan(false, false, true), vec![2, 1]);
    }
}
