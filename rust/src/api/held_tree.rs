//! Client-held queue and project-sessions-tree decisions. Dart keeps
//! queue objects, row maps, Session objects, l10n and the original
//! implementations as fallback.

const LIMIT: f64 = 9_007_199_254_740_992.0;

fn exact(v: f64) -> bool {
    v.is_finite() && v.abs() <= LIMIT
}

fn is_ascii_ws(b: u8) -> bool {
    matches!(b, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r')
}

/// Dart `String.trim` for ASCII-edged text: ["1", trimmed], ["0"]
/// empty after trim, ["-1"] decline when an edge char is non-ASCII so
/// Unicode trim stays Dart's. Internal non-ASCII is fine.
fn trim_plan(text: &str) -> Vec<String> {
    if text.chars().next().is_some_and(|c| !c.is_ascii())
        || text.chars().next_back().is_some_and(|c| !c.is_ascii())
    {
        return vec!["-1".to_string()];
    }
    let t = text.trim_matches(|c: char| c.is_ascii() && is_ascii_ws(c as u8));
    if t.is_empty() {
        vec!["0".to_string()]
    } else {
        vec!["1".to_string(), t.to_string()]
    }
}

/// Trim plan for held-queue enqueue/edit/restore text.
#[flutter_rust_bridge::frb(sync)]
pub fn held_trim_plan(text: String) -> Vec<String> {
    trim_plan(&text)
}

/// First sendable (not delivery-uncertain) index, or -1.
#[flutter_rust_bridge::frb(sync)]
pub fn held_first_sendable_index(uncertain: Vec<bool>) -> i32 {
    uncertain
        .iter()
        .position(|u| !u)
        .map_or(-1, |i| i32::try_from(i).unwrap_or(-1))
}

/// `park()`: 1 when a non-empty queue parks, 0 otherwise.
#[flutter_rust_bridge::frb(sync)]
pub fn held_park_code(count: i32) -> i32 {
    i32::from(count > 0)
}

/// `peekAuto` index: -1 when parked or nothing drainable; skips the
/// editor-open row and uncertain rows, in original order.
#[flutter_rust_bridge::frb(sync)]
pub fn held_peek_index(
    ids: Vec<String>,
    uncertain: Vec<bool>,
    parked: bool,
    has_skip: bool,
    skip_id: String,
) -> i32 {
    if parked || ids.len() != uncertain.len() {
        return -1;
    }
    for (i, (id, u)) in ids.iter().zip(&uncertain).enumerate() {
        if *u || (has_skip && *id == skip_id) {
            continue;
        }
        return i32::try_from(i).unwrap_or(-1);
    }
    -1
}

/// Index of `id` in `ids`, or -1 (promote/mark/clear/edit/remove).
#[flutter_rust_bridge::frb(sync)]
pub fn held_index_of(ids: Vec<String>, id: String) -> i32 {
    ids.iter()
        .position(|x| *x == id)
        .map_or(-1, |i| i32::try_from(i).unwrap_or(-1))
}

/// `takeHead` plan: [index or -1, parked-after 0/1]. Automatic drain
/// takes nothing while parked; manual lifts the park; emptying the
/// queue also clears it.
#[flutter_rust_bridge::frb(sync)]
pub fn held_take_plan(uncertain: Vec<bool>, parked: bool, manual: bool) -> Vec<i32> {
    let parked_i = i32::from(parked);
    if uncertain.is_empty() || (!manual && parked) {
        return vec![-1, parked_i];
    }
    let Some(index) = uncertain.iter().position(|u| !u) else {
        return vec![-1, parked_i];
    };
    let after = if manual || uncertain.len() == 1 { 0 } else { parked_i };
    vec![i32::try_from(index).unwrap_or(-1), after]
}

/// `remove(id)` plan: [removed-any 0/1, parked-after 0/1]. Removes
/// every matching row; an emptied queue clears the park.
#[flutter_rust_bridge::frb(sync)]
pub fn held_remove_plan(ids: Vec<String>, id: String, parked: bool) -> Vec<i32> {
    let kept = ids.iter().filter(|x| **x != id).count();
    let removed = i32::from(kept != ids.len());
    let after = if kept == 0 { 0 } else { i32::from(parked) };
    vec![removed, after]
}

/// `resolveUncertain` plan over uncertain turn ids (`has` marks a
/// present id): [index or -1, drop-row 0/1, parked-after 0/1].
#[flutter_rust_bridge::frb(sync)]
pub fn held_resolve_plan(
    turn_ids: Vec<String>,
    has: Vec<bool>,
    client_turn_id: String,
    accepted: bool,
    parked: bool,
) -> Vec<i32> {
    if turn_ids.len() != has.len() {
        return vec![-1, 0, i32::from(parked)];
    }
    let Some(index) = turn_ids
        .iter()
        .zip(&has)
        .position(|(t, h)| *h && *t == client_turn_id)
    else {
        return vec![-1, 0, i32::from(parked)];
    };
    let drop_row = i32::from(accepted);
    let after = if accepted && turn_ids.len() == 1 {
        0
    } else {
        i32::from(parked)
    };
    vec![i32::try_from(index).unwrap_or(-1), drop_row, after]
}

/// `_trimmedString`: ["1", trimmed], ["0"] null (non-string or blank),
/// ["-1"] decline non-ASCII edge.
#[flutter_rust_bridge::frb(sync)]
pub fn tree_trimmed_plan(is_string: bool, text: String) -> Vec<String> {
    if !is_string {
        return vec!["0".to_string()];
    }
    trim_plan(&text)
}

/// `_asInt`: [1, truncated], [0] not a number, [-1] decline
/// non-finite/inexact so Dart's own conversion (or throw) decides.
#[flutter_rust_bridge::frb(sync)]
pub fn tree_as_int_plan(is_num: bool, value: f64) -> Vec<f64> {
    if !is_num {
        return vec![0.0];
    }
    if !exact(value) {
        return vec![-1.0];
    }
    vec![1.0, value.trunc()]
}

/// `_asDouble`: [1, value], [0] not a number.
#[flutter_rust_bridge::frb(sync)]
pub fn tree_as_double_plan(is_num: bool, value: f64) -> Vec<f64> {
    if is_num {
        vec![1.0, value]
    } else {
        vec![0.0]
    }
}

/// Repo session count: reported value wins, else the lane rows sum.
#[flutter_rust_bridge::frb(sync)]
pub fn tree_session_count_plan(
    has_reported: bool,
    reported: f64,
    lane_counts: Vec<i32>,
) -> Vec<f64> {
    if has_reported {
        if exact(reported) {
            return vec![1.0, reported];
        }
        return vec![-1.0];
    }
    let sum: i64 = lane_counts.iter().map(|c| i64::from(*c)).sum();
    #[allow(clippy::cast_precision_loss)]
    let as_f64 = sum as f64;
    if exact(as_f64) {
        vec![1.0, as_f64]
    } else {
        vec![-1.0]
    }
}

/// `allSessions` de-dupe: first-seen indices in server order.
#[flutter_rust_bridge::frb(sync)]
pub fn tree_dedupe_indices(ids: Vec<String>) -> Vec<i32> {
    let mut seen: Vec<&str> = Vec::new();
    let mut out = Vec::new();
    for (i, id) in ids.iter().enumerate() {
        if seen.contains(&id.as_str()) {
            continue;
        }
        seen.push(id.as_str());
        out.push(i32::try_from(i).unwrap_or(-1));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn held_decisions() {
        assert_eq!(held_trim_plan("  hi there ".into()), vec!["1", "hi there"]);
        assert_eq!(held_trim_plan("   ".into()), vec!["0"]);
        assert_eq!(held_trim_plan("\u{00a0}hi".into()), vec!["-1"]);
        assert_eq!(held_trim_plan("héllo".into()), vec!["1", "héllo"]);
        assert_eq!(held_first_sendable_index(vec![true, false]), 1);
        assert_eq!(held_first_sendable_index(vec![true]), -1);
        assert_eq!(held_park_code(0), 0);
        assert_eq!(held_park_code(2), 1);
        let ids = vec!["a".to_string(), "b".to_string(), "c".to_string()];
        assert_eq!(
            held_peek_index(ids.clone(), vec![false, false, false], true, false, String::new()),
            -1
        );
        assert_eq!(
            held_peek_index(ids.clone(), vec![true, false, false], false, true, "b".into()),
            2
        );
        assert_eq!(held_index_of(ids.clone(), "c".into()), 2);
        assert_eq!(held_index_of(ids.clone(), "z".into()), -1);
        assert_eq!(held_take_plan(vec![true, false], true, false), vec![-1, 1]);
        assert_eq!(held_take_plan(vec![true, false], true, true), vec![1, 0]);
        assert_eq!(held_take_plan(vec![false], false, false), vec![0, 0]);
        assert_eq!(held_take_plan(vec![true], false, true), vec![-1, 0]);
        assert_eq!(held_remove_plan(ids.clone(), "b".into(), true), vec![1, 1]);
        assert_eq!(
            held_remove_plan(vec!["a".into()], "a".into(), true),
            vec![1, 0]
        );
        assert_eq!(held_remove_plan(ids, "z".into(), true), vec![0, 1]);
        assert_eq!(
            held_resolve_plan(
                vec!["t1".into(), String::new()],
                vec![true, false],
                "t1".into(),
                true,
                true
            ),
            vec![0, 1, 1]
        );
        assert_eq!(
            held_resolve_plan(vec!["t1".into()], vec![true], "t1".into(), false, true),
            vec![0, 0, 1]
        );
        assert_eq!(
            held_resolve_plan(vec!["t1".into()], vec![true], "zz".into(), true, true),
            vec![-1, 0, 1]
        );
    }

    #[test]
    fn tree_decisions() {
        assert_eq!(tree_trimmed_plan(false, "x".into()), vec!["0"]);
        assert_eq!(tree_trimmed_plan(true, " x ".into()), vec!["1", "x"]);
        assert_eq!(tree_trimmed_plan(true, " ".into()), vec!["0"]);
        assert_eq!(tree_as_int_plan(true, 3.9), vec![1.0, 3.0]);
        assert_eq!(tree_as_int_plan(true, -3.9), vec![1.0, -3.0]);
        assert_eq!(tree_as_int_plan(false, 3.0), vec![0.0]);
        assert_eq!(tree_as_int_plan(true, f64::NAN), vec![-1.0]);
        assert_eq!(tree_as_double_plan(true, 2.5), vec![1.0, 2.5]);
        assert_eq!(tree_as_double_plan(false, 2.5), vec![0.0]);
        assert_eq!(tree_session_count_plan(true, 7.0, vec![1, 2]), vec![1.0, 7.0]);
        assert_eq!(tree_session_count_plan(false, 0.0, vec![1, 2]), vec![1.0, 3.0]);
        assert_eq!(
            tree_dedupe_indices(vec!["a".into(), "b".into(), "a".into(), "c".into()]),
            vec![0, 1, 3]
        );
    }
}
