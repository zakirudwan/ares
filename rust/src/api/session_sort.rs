//! Session organisation sort/group decisions.
//!
//! Dart keeps Session objects, localised labels and the
//! original logic as fallback. Full ties decline because
//! Dart sort is not stable.

/// Sorted row indices for a SessionSort code (0 recent
/// identity, 1 created, 2 status, 3 tokens, 4 cost).
/// Values descend, missing values sort last, ties break
/// by last-active descending. [-1] declines ragged,
/// non-finite or fully tied input.
#[flutter_rust_bridge::frb(sync)]
pub fn session_sort_plan(
    sort_code: i32,
    has_value: Vec<bool>,
    values: Vec<f64>,
    last_active: Vec<f64>,
) -> Vec<i32> {
    let n = values.len();
    if !(0..=4).contains(&sort_code)
        || has_value.len() != n
        || last_active.len() != n
        || last_active.iter().any(|v| !v.is_finite())
        || values
            .iter()
            .zip(has_value.iter())
            .any(|(v, has)| *has && !v.is_finite())
    {
        return vec![-1];
    }
    if sort_code == 0 {
        return (0..n as i32).collect();
    }
    let mut idx: Vec<usize> = (0..n).collect();
    idx.sort_by(|&a, &b| {
        let ord = match (has_value[a], has_value[b]) {
            (false, false) => std::cmp::Ordering::Equal,
            (false, true) => std::cmp::Ordering::Greater,
            (true, false) => std::cmp::Ordering::Less,
            (true, true) => values[b]
                .partial_cmp(&values[a])
                .unwrap_or(std::cmp::Ordering::Equal),
        };
        ord.then_with(|| {
            last_active[b]
                .partial_cmp(&last_active[a])
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });
    // Fully tied rows have no defined Dart order. The comparator
    // above is a total preorder whose Equal classes are exactly the
    // full ties (NaN/inf already declined), so they are contiguous
    // after sorting and a windows scan finds the same ties the old
    // O(n^2) pair scan did.
    if idx.windows(2).any(|w| {
        let (a, b) = (w[0], w[1]);
        has_value[a] == has_value[b]
            && (!has_value[a] || values[a] == values[b])
            && last_active[a] == last_active[b]
    }) {
        return vec![-1];
    }
    idx.into_iter().map(|i| i as i32).collect()
}

/// Whether a sort menu entry is enabled: current sort
/// always, tokens/cost only when some row has a value.
#[flutter_rust_bridge::frb(sync)]
pub fn session_sort_enabled_code(
    sort_code: i32,
    is_current: bool,
    any_value: bool,
) -> i32 {
    if is_current || !(3..=4).contains(&sort_code) {
        1
    } else if any_value {
        1
    } else {
        0
    }
}

/// Labelled groups flattened as
/// [group_count, size, row_indices..., size, ...] in
/// first-seen label order, matching Dart map insertion.
#[flutter_rust_bridge::frb(sync)]
pub fn session_groups_plan(labels: Vec<String>) -> Vec<i32> {
    let mut order: Vec<&str> = Vec::new();
    let mut groups: Vec<Vec<i32>> = Vec::new();
    for (i, label) in labels.iter().enumerate() {
        match order.iter().position(|l| *l == label.as_str()) {
            Some(g) => groups[g].push(i as i32),
            None => {
                order.push(label.as_str());
                groups.push(vec![i as i32]);
            }
        }
    }
    let mut out = vec![groups.len() as i32];
    for group in groups {
        out.push(group.len() as i32);
        out.extend(group);
    }
    out
}

/// Which detail parts show: bit 1 model, bit 2 tokens,
/// bit 4 cost. Formatting stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn session_details_mask(
    has_model: bool,
    has_tokens: bool,
    has_cost: bool,
) -> i32 {
    (has_model as i32) | ((has_tokens as i32) << 1) | ((has_cost as i32) << 2)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sort_desc_missing_last_tie_last_active() {
        // a=5 tokens, b=0, x missing -> a,b,x
        assert_eq!(
            session_sort_plan(
                3,
                vec![true, true, false],
                vec![5.0, 0.0, 0.0],
                vec![1.0, 2.0, 3.0]
            ),
            vec![0, 1, 2]
        );
        assert_eq!(
            session_sort_plan(0, vec![true], vec![1.0], vec![1.0]),
            vec![0]
        );
        // Full tie declines.
        assert_eq!(
            session_sort_plan(
                4,
                vec![true, true],
                vec![1.0, 1.0],
                vec![2.0, 2.0]
            ),
            vec![-1]
        );
        assert_eq!(
            session_sort_plan(3, vec![true], vec![f64::NAN], vec![1.0]),
            vec![-1]
        );
        // Full tie, both missing.
        assert_eq!(
            session_sort_plan(
                3,
                vec![false, false],
                vec![0.0, 9.0],
                vec![2.0, 2.0]
            ),
            vec![-1]
        );
        // Same value, different last-active: no decline.
        assert_eq!(
            session_sort_plan(
                3,
                vec![true, true],
                vec![1.0, 1.0],
                vec![1.0, 2.0]
            ),
            vec![1, 0]
        );
        // -0.0 == +0.0 full tie declines.
        assert_eq!(
            session_sort_plan(
                3,
                vec![true, true],
                vec![-0.0, 0.0],
                vec![2.0, 2.0]
            ),
            vec![-1]
        );
        // sort_code 0 identity even with a full tie.
        assert_eq!(
            session_sort_plan(
                0,
                vec![true, true],
                vec![1.0, 1.0],
                vec![2.0, 2.0]
            ),
            vec![0, 1]
        );
        // Missing NaN value is ignored; missing sorts last.
        assert_eq!(
            session_sort_plan(
                3,
                vec![false, true],
                vec![f64::NAN, 1.0],
                vec![9.0, 1.0]
            ),
            vec![1, 0]
        );
        assert_eq!(session_sort_enabled_code(3, false, false), 0);
        assert_eq!(session_sort_enabled_code(3, true, false), 1);
        assert_eq!(session_sort_enabled_code(1, false, false), 1);
    }

    #[test]
    fn groups_first_seen_order() {
        assert_eq!(
            session_groups_plan(vec![
                "b".into(),
                "a".into(),
                "b".into()
            ]),
            vec![2, 2, 0, 2, 1, 1]
        );
        assert_eq!(session_details_mask(true, false, true), 5);
    }
}
