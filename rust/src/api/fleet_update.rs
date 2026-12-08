//! Fleet update decisions.
//!
//! Dart keeps hosts, targets, offers, reservations and the original
//! logic as fallback. Only terminal-state, eligibility, skip-kind
//! and duplicate-installation decisions move.

const TERMINAL_STATES: [&str; 5] = [
    "Updated",
    "Updated; follow-up required",
    "Partially updated",
    "Update failed",
    "Update refused",
];

/// 1 when a receipt state ends an update request.
#[flutter_rust_bridge::frb(sync)]
pub fn fleet_terminal_code(state: String) -> i32 {
    if TERMINAL_STATES.contains(&state.as_str()) {
        1
    } else {
        0
    }
}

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

/// 0 direct gateway proceeds, 1 cloud-managed skip, 2 other skip.
#[flutter_rust_bridge::frb(sync)]
pub fn fleet_kind_skip_code(kind: String) -> i32 {
    match kind.as_str() {
        "direct" => 0,
        "cloud" => 1,
        _ => 2,
    }
}

/// Per-row 1 when the row can start but its installation was already
/// seen (seeded from pending offers, then earlier startable rows).
/// Rows that cannot start never add to the seen set, matching the
/// Dart short-circuit. Ragged inputs decline with [-1].
#[flutter_rust_bridge::frb(sync)]
pub fn fleet_dedupe_plan(
    seen: Vec<String>,
    installs: Vec<String>,
    can_start: Vec<i32>,
) -> Vec<i32> {
    if installs.len() != can_start.len() {
        return vec![-1];
    }
    let mut seen: Vec<String> = seen;
    installs
        .iter()
        .zip(can_start.iter())
        .map(|(install, start)| {
            if *start == 1 {
                if seen.iter().any(|item| item == install) {
                    1
                } else {
                    seen.push(install.clone());
                    0
                }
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
        assert_eq!(fleet_terminal_code("Updated".into()), 1);
        assert_eq!(fleet_terminal_code("Update refused".into()), 1);
        assert_eq!(fleet_terminal_code("Accepted; awaiting receipt".into()), 0);
        assert_eq!(fleet_can_start_code(true, false, true, false, false), 1);
        assert_eq!(fleet_can_start_code(true, true, true, false, false), 0);
        assert_eq!(fleet_can_start_code(false, false, true, false, false), 0);
        assert_eq!(fleet_can_start_code(true, false, false, false, false), 0);
        assert_eq!(fleet_can_start_code(true, false, true, true, false), 0);
        assert_eq!(fleet_can_start_code(true, false, true, false, true), 0);
        assert_eq!(fleet_kind_skip_code("direct".into()), 0);
        assert_eq!(fleet_kind_skip_code("cloud".into()), 1);
        assert_eq!(fleet_kind_skip_code("relay".into()), 2);
        assert_eq!(
            fleet_dedupe_plan(
                vec!["a".into()],
                vec!["a".into(), "b".into(), "b".into(), "c".into(), "c".into()],
                vec![1, 1, 1, 0, 1],
            ),
            vec![1, 0, 1, 0, 0]
        );
        assert_eq!(
            fleet_dedupe_plan(vec![], vec!["a".into()], vec![]),
            vec![-1]
        );
    }
}
