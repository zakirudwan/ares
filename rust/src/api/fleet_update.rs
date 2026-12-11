//! Fleet update decisions.
//!
//! Dart keeps hosts, targets, offers, reservations, installation
//! ids, receipt states and the original logic as fallback. Only
//! eligibility and duplicate-installation decisions move, as
//! flags and indexes. Terminal-state and kind classification are
//! single string comparisons and stay in Dart.

/// 1 when a row may start: eligible offer, not handed off, target
/// current, host not busy installing, installation not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn fleet_can_start_code(
    eligible: bool,
    handed_off: bool,
    target_current: bool,
    busy_installation: bool,
    busy_offer: bool,
) -> i32 {
    if eligible && !handed_off && target_current && !busy_installation && !busy_offer {
        1
    } else {
        0
    }
}

/// Per-row 1 when the row can start but its installation was already
/// seen (seeded from pending offers, then earlier startable rows).
/// Dart computes the equality: `seen_initial` says the row's
/// installation was in the seeded set, `first_can_start` is the
/// index of the first startable row with the same installation
/// (-1 for rows that cannot start). Rows that cannot start never
/// add to the seen set, matching the Dart short-circuit. Ragged
/// or impossible inputs decline with [-1].
#[flutter_rust_bridge::frb(sync)]
pub fn fleet_dedupe_plan(
    seen_initial: Vec<bool>,
    first_can_start: Vec<i32>,
    can_start: Vec<i32>,
) -> Vec<i32> {
    if seen_initial.len() != can_start.len() || first_can_start.len() != can_start.len() {
        return vec![-1];
    }
    for (i, start) in can_start.iter().enumerate() {
        let first = first_can_start[i];
        match start {
            0 => {
                if first != -1 {
                    return vec![-1];
                }
            }
            1 => {
                if first < 0 || first as usize > i {
                    return vec![-1];
                }
                let f = first as usize;
                if can_start[f] != 1 || first_can_start[f] != first {
                    return vec![-1];
                }
            }
            _ => return vec![-1],
        }
    }
    can_start
        .iter()
        .enumerate()
        .map(|(i, start)| {
            if *start == 1 && (seen_initial[i] || first_can_start[i] < i as i32) {
                1
            } else {
                0
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fleet_decisions() {
        assert_eq!(fleet_can_start_code(true, false, true, false, false), 1);
        assert_eq!(fleet_can_start_code(true, true, true, false, false), 0);
        assert_eq!(fleet_can_start_code(false, false, true, false, false), 0);
        assert_eq!(fleet_can_start_code(true, false, false, false, false), 0);
        assert_eq!(fleet_can_start_code(true, false, true, true, false), 0);
        assert_eq!(fleet_can_start_code(true, false, true, false, true), 0);
        // Seeded "a"; rows a, b, b, c(not startable), c.
        assert_eq!(
            fleet_dedupe_plan(
                vec![true, false, false, false, false],
                vec![0, 1, 1, -1, 4],
                vec![1, 1, 1, 0, 1],
            ),
            vec![1, 0, 1, 0, 0]
        );
        // Seeded duplicate also blocks the later same-install row.
        assert_eq!(
            fleet_dedupe_plan(vec![true, true], vec![0, 0], vec![1, 1]),
            vec![1, 1]
        );
        assert_eq!(fleet_dedupe_plan(vec![], vec![], vec![]), Vec::<i32>::new());
        // Declines: ragged, bad can_start, first out of range,
        // first pointing at a non-startable or non-first row,
        // non-startable row carrying a first index.
        assert_eq!(fleet_dedupe_plan(vec![false], vec![0], vec![]), vec![-1]);
        assert_eq!(fleet_dedupe_plan(vec![false], vec![0], vec![2]), vec![-1]);
        assert_eq!(fleet_dedupe_plan(vec![false], vec![1], vec![1]), vec![-1]);
        assert_eq!(
            fleet_dedupe_plan(vec![false, false], vec![-1, 0], vec![0, 1]),
            vec![-1]
        );
        assert_eq!(
            fleet_dedupe_plan(vec![false, false, false], vec![0, 0, 1], vec![1, 1, 1]),
            vec![-1]
        );
        assert_eq!(fleet_dedupe_plan(vec![false], vec![0], vec![0]), vec![-1]);
    }
}
