//! Retained-scope set and canonical session winner plans.
//!
//! Display items, session objects and Dart originals stay in Dart.

/// Scopes of retained outcomes whose lifecycle code is unknown (2).
/// Ragged parallel lists decline None so Dart keeps its own logic.
#[flutter_rust_bridge::frb(sync)]
pub fn retained_scopes_plan(
    outcome_ids: Vec<String>,
    outcome_codes: Vec<i32>,
    scope_counts: Vec<i32>,
    scopes_flat: Vec<String>,
    retained_ids: Vec<String>,
) -> Option<Vec<String>> {
    if outcome_ids.len() != outcome_codes.len() || outcome_ids.len() != scope_counts.len() {
        return None;
    }
    let total: i64 = scope_counts.iter().map(|c| *c as i64).sum();
    if total < 0 || total as usize != scopes_flat.len() {
        return None;
    }
    let mut out: Vec<String> = Vec::new();
    let mut offset = 0usize;
    for i in 0..outcome_ids.len() {
        let count = scope_counts[i];
        if count < 0 {
            return None;
        }
        let count = count as usize;
        if outcome_codes[i] == 2 && retained_ids.contains(&outcome_ids[i]) {
            for scope in &scopes_flat[offset..offset + count] {
                if !out.contains(scope) {
                    out.push(scope.clone());
                }
            }
        }
        offset += count;
    }
    Some(out)
}

fn activity(last_active: f64, started_at: f64) -> f64 {
    let value = if last_active > 0.0 {
        last_active
    } else {
        started_at
    };
    if value.is_finite() {
        value
    } else {
        0.0
    }
}

/// Winner row index per lineage root, in first-seen root order.
/// Continuation beats root, then activity, creation, id. Non-ASCII
/// ids or NaN creation decline [-1] for Dart compareTo semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_session_winners(
    ids: Vec<String>,
    roots: Vec<String>,
    has_root: Vec<bool>,
    last_active: Vec<f64>,
    started_at: Vec<f64>,
) -> Vec<i32> {
    let n = ids.len();
    if roots.len() != n || has_root.len() != n || last_active.len() != n || started_at.len() != n {
        return vec![-1];
    }
    if ids.iter().any(|id| !id.is_ascii()) || started_at.iter().any(|v| v.is_nan()) {
        return vec![-1];
    }
    let root_of = |i: usize| -> &str {
        if has_root[i] {
            &roots[i]
        } else {
            &ids[i]
        }
    };
    let mut order: Vec<&str> = Vec::new();
    let mut winners: Vec<usize> = Vec::new();
    for i in 0..n {
        let root = root_of(i);
        match order.iter().position(|r| *r == root) {
            None => {
                order.push(root);
                winners.push(i);
            }
            Some(pos) => {
                let prev = winners[pos];
                let cont = |j: usize| i32::from(ids[j] != root);
                let better = cont(i)
                    .cmp(&cont(prev))
                    .then_with(|| {
                        activity(last_active[i], started_at[i])
                            .partial_cmp(&activity(last_active[prev], started_at[prev]))
                            .unwrap_or(std::cmp::Ordering::Equal)
                    })
                    .then_with(|| {
                        started_at[i]
                            .partial_cmp(&started_at[prev])
                            .unwrap_or(std::cmp::Ordering::Equal)
                    })
                    .then_with(|| ids[i].cmp(&ids[prev]));
                if better == std::cmp::Ordering::Greater {
                    winners[pos] = i;
                }
            }
        }
    }
    winners.iter().map(|i| *i as i32).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn retained_scopes_match_dart() {
        let plan = retained_scopes_plan(
            vec!["a".into(), "b".into(), "c".into()],
            vec![2, 0, 2],
            vec![2, 1, 1],
            vec!["s1".into(), "s2".into(), "s3".into(), "s2".into()],
            vec!["a".into(), "c".into()],
        );
        assert_eq!(plan, Some(vec!["s1".to_string(), "s2".to_string()]));
        assert_eq!(
            retained_scopes_plan(vec![], vec![1], vec![], vec![], vec![]),
            None
        );
    }

    #[test]
    fn canonical_winners_match_dart() {
        // root r, continuation c beats root; competing tips by activity.
        let plan = canonical_session_winners(
            vec!["r".into(), "c".into(), "x".into(), "y".into()],
            vec!["".into(), "r".into(), "x".into(), "x".into()],
            vec![false, true, true, true],
            vec![100.0, 1.0, 5.0, 9.0],
            vec![1.0, 2.0, 1.0, 1.0],
        );
        assert_eq!(plan, vec![1, 3]);
        assert_eq!(
            canonical_session_winners(
                vec!["é".into()],
                vec!["".into()],
                vec![false],
                vec![0.0],
                vec![0.0]
            ),
            vec![-1]
        );
    }
}
