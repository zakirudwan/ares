//! Chat pin ordering and confirmed-pin plans from
//! `lib/core/services/chat_pins.dart`.
//!
//! Session objects and the confirmed-pin map stay Dart; Dart keeps
//! the original expressions as fallback when the native library is
//! unavailable or a plan declines (a lone `-1`).

use std::collections::HashSet;

/// Dart `orderPinnedChatsFirst`: row order with duplicates dropped
/// (first occurrence wins) and pinned rows first, incoming order
/// kept within each group. `pinned` is Dart `isPinnedChat` per row.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_pins_order_plan(ids: Vec<String>, pinned: Vec<bool>) -> Vec<i32> {
    if ids.len() != pinned.len() {
        return vec![-1];
    }
    let mut seen: HashSet<&str> = HashSet::new();
    let rows: Vec<usize> = (0..ids.len())
        .filter(|&index| seen.insert(ids[index].as_str()))
        .collect();
    rows.iter()
        .filter(|&&index| pinned[index])
        .chain(rows.iter().filter(|&&index| !pinned[index]))
        .map(|&index| index as i32)
        .collect()
}

fn pin_matches(
    key: &str,
    root_id: Option<&str>,
    row_id: &str,
    row_root_id: Option<&str>,
) -> bool {
    row_id == key
        || row_root_id == Some(key)
        || match root_id {
            Some(root) => row_id == root || row_root_id == Some(root),
            None => false,
        }
}

/// Dart `ConfirmedChatPins.record`: indices of stored pins the new
/// record supersedes, by whole-lineage matching. Empty root strings
/// arrive with the matching flag false.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_pin_record_remove_plan(
    keys: Vec<String>,
    root_ids: Vec<String>,
    has_root: Vec<bool>,
    session_id: String,
    session_root_id: String,
    session_has_root: bool,
) -> Vec<i32> {
    if keys.len() != root_ids.len() || keys.len() != has_root.len() {
        return vec![-1];
    }
    let session_root = session_has_root.then_some(session_root_id.as_str());
    (0..keys.len())
        .filter(|&index| {
            pin_matches(
                &keys[index],
                has_root[index].then_some(root_ids[index].as_str()),
                &session_id,
                session_root,
            )
        })
        .map(|index| index as i32)
        .collect()
}

/// Dart `ConfirmedChatPins.pinnedAfter`: -1 none, 0 unpinned,
/// 1 pinned. The newest revision after `observed_revision` wins;
/// ties keep the earlier entry, as in Dart. Revisions travel as
/// f64, exact for any realistic counter.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn chat_pin_latest_plan(
    keys: Vec<String>,
    root_ids: Vec<String>,
    has_root: Vec<bool>,
    revisions: Vec<f64>,
    pinned: Vec<bool>,
    row_id: String,
    row_root_id: String,
    row_has_root: bool,
    observed_revision: f64,
) -> i32 {
    if keys.len() != root_ids.len()
        || keys.len() != has_root.len()
        || keys.len() != revisions.len()
        || keys.len() != pinned.len()
    {
        return -1;
    }
    let row_root = row_has_root.then_some(row_root_id.as_str());
    let mut latest: Option<usize> = None;
    for index in 0..keys.len() {
        if revisions[index] > observed_revision
            && latest.is_none_or(|best| revisions[index] > revisions[best])
            && pin_matches(
                &keys[index],
                has_root[index].then_some(root_ids[index].as_str()),
                &row_id,
                row_root,
            )
        {
            latest = Some(index);
        }
    }
    match latest {
        Some(index) => pinned[index] as i32,
        None => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn strings(values: &[&str]) -> Vec<String> {
        values.iter().map(|value| value.to_string()).collect()
    }

    #[test]
    fn order_dedupes_and_pins_first() {
        assert_eq!(
            chat_pins_order_plan(
                strings(&["a", "b", "a", "c"]),
                vec![false, true, true, false]
            ),
            vec![1, 0, 3]
        );
    }

    #[test]
    fn record_removes_whole_lineage() {
        assert_eq!(
            chat_pin_record_remove_plan(
                strings(&["x", "y", "z"]),
                strings(&["root", "", ""]),
                vec![true, false, false],
                "y".into(),
                "root".into(),
                true,
            ),
            vec![0, 1]
        );
    }

    #[test]
    fn latest_after_observed_wins() {
        let plan = |observed: f64| {
            chat_pin_latest_plan(
                strings(&["a", "b"]),
                strings(&["", ""]),
                vec![false, false],
                vec![5.0, 9.0],
                vec![true, false],
                "b".into(),
                "a".into(),
                true,
                observed,
            )
        };
        assert_eq!(plan(1.0), 0);
        assert_eq!(plan(6.0), 0);
        assert_eq!(plan(9.0), -1);
    }
}
