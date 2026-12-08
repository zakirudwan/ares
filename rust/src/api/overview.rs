//! Projects tree overview decisions. Dart keeps maps, objects and
//! originals as fallback.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\r' | '\x0b' | '\x0c'))
}
fn edge_non_ascii(s: &str) -> bool {
    let t = trim_ascii(s);
    t.chars().next().is_some_and(|c| !c.is_ascii())
        || t.chars().last().is_some_and(|c| !c.is_ascii())
}

/// ["1", trimmed], ["0"] null, ["-1"] decline (non-String handled by
/// caller flag; non-ASCII edge keeps Dart Unicode trim exact).
#[flutter_rust_bridge::frb(sync)]
pub fn overview_trimmed_plan(is_string: bool, value: String) -> Vec<String> {
    if !is_string {
        return vec!["0".into()];
    }
    if edge_non_ascii(&value) {
        return vec!["-1".into()];
    }
    let t = trim_ascii(&value);
    if t.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), t.into()]
    }
}

/// kind 0 other, 1 int, 2 num. [1, value], [0] null, [-1] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_as_int_plan(kind: i32, value: f64) -> Vec<f64> {
    match kind {
        0 => vec![0.0],
        1 | 2 => {
            if !value.is_finite() || value.abs() > 9007199254740992.0 {
                vec![-1.0]
            } else {
                vec![1.0, value.trunc()]
            }
        }
        _ => vec![-1.0],
    }
}

/// [1, value], [0] null.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_as_double_plan(is_num: bool, value: f64) -> Vec<f64> {
    if is_num { vec![1.0, value] } else { vec![0.0] }
}

/// ["1", ids...] deduped first-seen trimmed, ["-1"] decline ragged or
/// non-ASCII edge.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_scoped_plan(entries: Vec<String>, is_string: Vec<bool>) -> Vec<String> {
    if entries.len() != is_string.len() {
        return vec!["-1".into()];
    }
    let mut out = vec!["1".to_string()];
    for (e, s) in entries.iter().zip(&is_string) {
        if !s {
            continue;
        }
        if edge_non_ascii(e) {
            return vec!["-1".into()];
        }
        let t = trim_ascii(e);
        if !t.is_empty() && !out[1..].iter().any(|x| x == t) {
            out.push(t.into());
        }
    }
    out
}

/// Index of active id in project ids, -1 none.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_active_index(ids: Vec<String>, has_active: bool, active: String) -> i32 {
    if !has_active {
        return -1;
    }
    ids.iter().position(|x| *x == active).map_or(-1, |i| i as i32)
}

/// Flattened [session, owner, ...] later project wins, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_session_owner_plan(
    project_ids: Vec<String>,
    counts: Vec<i32>,
    flat: Vec<String>,
) -> Vec<String> {
    if project_ids.len() != counts.len()
        || counts.iter().any(|c| *c < 0)
        || counts.iter().map(|c| *c as usize).sum::<usize>() != flat.len()
    {
        return vec!["-1".into()];
    }
    let mut pairs: Vec<(String, String)> = Vec::new();
    let mut at = 0usize;
    for (pid, c) in project_ids.iter().zip(&counts) {
        for sid in &flat[at..at + *c as usize] {
            if let Some(slot) = pairs.iter_mut().find(|(s, _)| s == sid) {
                slot.1 = pid.clone();
            } else {
                pairs.push((sid.clone(), pid.clone()));
            }
        }
        at += *c as usize;
    }
    let mut out = vec!["1".to_string()];
    for (s, o) in pairs {
        out.push(s);
        out.push(o);
    }
    out
}

/// Indices of user-owned projects, [-1] decline ragged.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_user_indices(is_auto: Vec<bool>, is_no_project: Vec<bool>) -> Vec<i32> {
    if is_auto.len() != is_no_project.len() {
        return vec![-1];
    }
    is_auto
        .iter()
        .zip(&is_no_project)
        .enumerate()
        .filter(|(_, (a, n))| !**a && !**n)
        .map(|(i, _)| i as i32)
        .collect()
}

/// 1 user-owned, 0 not.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_user_owned_code(is_auto: bool, is_no_project: bool) -> i32 {
    i32::from(!is_auto && !is_no_project)
}

/// 1 claimed, 0 not.
#[flutter_rust_bridge::frb(sync)]
pub fn overview_claims_code(scoped: Vec<String>, session: String) -> i32 {
    i32::from(scoped.iter().any(|x| *x == session))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn overview_decisions() {
        assert_eq!(overview_trimmed_plan(true, " a ".into()), ["1", "a"]);
        assert_eq!(overview_trimmed_plan(true, "  ".into()), ["0"]);
        assert_eq!(overview_trimmed_plan(false, "a".into()), ["0"]);
        assert_eq!(overview_as_int_plan(2, 3.9), [1.0, 3.0]);
        assert_eq!(overview_as_int_plan(0, 3.0), [0.0]);
        assert_eq!(overview_as_double_plan(true, 1.5), [1.0, 1.5]);
        assert_eq!(
            overview_scoped_plan(vec![" a ".into(), "a".into(), "".into()], vec![true, true, true]),
            ["1", "a"]
        );
        assert_eq!(overview_active_index(vec!["a".into()], true, "a".into()), 0);
        assert_eq!(
            overview_session_owner_plan(
                vec!["p1".into(), "p2".into()],
                vec![1, 1],
                vec!["s".into(), "s".into()]
            ),
            ["1", "s", "p2"]
        );
        assert_eq!(overview_user_indices(vec![false, true], vec![false, false]), [0]);
        assert_eq!(overview_user_owned_code(false, false), 1);
        assert_eq!(overview_claims_code(vec!["s".into()], "s".into()), 1);
    }
    #[test]
    fn overview_declines() {
        assert_eq!(overview_trimmed_plan(true, "\u{00a0}a".into()), ["-1"]);
        assert_eq!(overview_as_int_plan(2, f64::INFINITY), [-1.0]);
        assert_eq!(overview_scoped_plan(vec!["a".into()], vec![]), ["-1"]);
        assert_eq!(
            overview_session_owner_plan(vec!["p".into()], vec![2], vec!["s".into()]),
            ["-1"]
        );
        assert_eq!(overview_user_indices(vec![true], vec![]), [-1]);
    }
}
