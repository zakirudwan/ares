//! Port of the ranking plan in `buildHomeDigest`
//! (`lib/core/utils/home_digest.dart`).
//!
//! Dart keeps the sessions, labels and l10n; Rust only decides which
//! session index lands in which Home section, in which order. The plan
//! is `[blocked, total0, shown0, idx.., total1, shown1, idx.., ..]` for
//! the four section kinds in declaration order (needsYou, running,
//! continueWorking, completedRecently). An empty plan means "fall back
//! to the Dart original": length mismatch, a non-finite activity time,
//! or an exact activity tie inside one section (Dart's `List.sort` is
//! not stable, so tie order is not claimed identical).

#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn home_digest_plan(
    skip: Vec<bool>,
    has_ended: Vec<bool>,
    ended_at: Vec<f64>,
    last_active: Vec<f64>,
    started_at: Vec<f64>,
    attention: Vec<bool>,
    running: Vec<bool>,
    archived_set: Vec<bool>,
    continue_floor: f64,
    completed_floor: f64,
    section_limit: i32,
) -> Vec<i64> {
    let n = skip.len();
    if section_limit <= 0
        || has_ended.len() != n
        || ended_at.len() != n
        || last_active.len() != n
        || started_at.len() != n
        || attention.len() != n
        || running.len() != n
        || archived_set.len() != n
    {
        return Vec::new();
    }
    // Buckets in HomeSectionKind declaration order.
    let mut buckets: [Vec<(usize, f64)>; 4] = Default::default();
    let mut blocked: i64 = 0;
    for i in 0..n {
        if skip[i] {
            continue;
        }
        let finished = has_ended[i];
        let activity_at = if finished {
            ended_at[i]
        } else if last_active[i] > 0.0 {
            last_active[i]
        } else {
            started_at[i]
        };
        if !activity_at.is_finite() {
            return Vec::new();
        }
        if attention[i] {
            // Blocked work is never aged out.
            blocked += 1;
            buckets[0].push((i, activity_at));
        } else if running[i] {
            buckets[1].push((i, activity_at));
        } else if finished {
            if archived_set[i] || activity_at < completed_floor {
                continue;
            }
            buckets[3].push((i, activity_at));
        } else {
            if archived_set[i] || activity_at < continue_floor {
                continue;
            }
            buckets[2].push((i, activity_at));
        }
    }
    let mut plan = vec![blocked];
    for bucket in &mut buckets {
        bucket.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
        // Exact tie: Dart sort order is unspecified, do not claim parity.
        if bucket.windows(2).any(|w| w[0].1 == w[1].1) {
            return Vec::new();
        }
        let total = bucket.len() as i64;
        let shown = total.min(section_limit as i64);
        plan.push(total);
        plan.push(shown);
        for (index, _) in bucket.iter().take(shown as usize) {
            plan.push(*index as i64);
        }
    }
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan() -> Vec<i64> {
        // 0 blocked old, 1 running, 2 continue recent, 3 continue older,
        // 4 completed recent, 5 completed too old, 6 skipped, 7 archived set.
        home_digest_plan(
            vec![false, false, false, false, false, false, true, false],
            vec![false, false, false, false, true, true, false, false],
            vec![0.0, 0.0, 0.0, 0.0, 900.0, 100.0, 0.0, 0.0],
            vec![10.0, 950.0, 980.0, 700.0, 0.0, 0.0, 999.0, 990.0],
            vec![0.0; 8],
            vec![true, false, false, false, false, false, false, false],
            vec![false, true, false, false, false, false, false, false],
            vec![false, false, false, false, false, false, false, true],
            500.0,
            500.0,
            5,
        )
    }

    #[test]
    fn golden_plan() {
        assert_eq!(
            plan(),
            vec![
                1, // blocked
                1, 1, 0, // needsYou
                1, 1, 1, // running
                2, 2, 2, 3, // continueWorking, newest first
                1, 1, 4, // completedRecently
            ]
        );
    }

    #[test]
    fn cap_and_fallbacks() {
        // Section cap keeps the newest, total stays true.
        let capped = home_digest_plan(
            vec![false; 3],
            vec![false; 3],
            vec![0.0; 3],
            vec![3.0, 9.0, 6.0],
            vec![0.0; 3],
            vec![false; 3],
            vec![false; 3],
            vec![false; 3],
            0.0,
            0.0,
            2,
        );
        assert_eq!(capped, vec![0, 0, 0, 0, 0, 3, 2, 1, 2, 0, 0]);
        // Exact tie inside a bucket falls back to Dart.
        let tie = home_digest_plan(
            vec![false; 2],
            vec![false; 2],
            vec![0.0; 2],
            vec![5.0, 5.0],
            vec![0.0; 2],
            vec![false; 2],
            vec![false; 2],
            vec![false; 2],
            0.0,
            0.0,
            5,
        );
        assert!(tie.is_empty());
        // Non-finite activity falls back; lastActive 0 uses startedAt.
        let nan = home_digest_plan(
            vec![false],
            vec![true],
            vec![f64::NAN],
            vec![0.0],
            vec![0.0],
            vec![false],
            vec![false],
            vec![false],
            0.0,
            0.0,
            5,
        );
        assert!(nan.is_empty());
    }
}
