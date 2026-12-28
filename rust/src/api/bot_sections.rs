//! Bot roster section plans from `lib/core/services/bot_sections.dart`.
//!
//! Section records, storage and roster UI stay Dart. A lone `-1`
//! decline from the normalize/sort plans keeps the plain Dart
//! expression; anything else malformed — including a `None` adopt
//! plan — or a native failure is a fail-loud plan error
//! (`BotSectionsPlanError` throws in Dart) — it does not fall back
//! to the Dart original at that layer, though a caller catching
//! generically may still fall back.

use std::collections::{HashMap, HashSet};

fn ascii_only(values: &[String]) -> bool {
    values.iter().all(|value| value.is_ascii())
}

/// Dart `normalizeBotSections`: indices of entries kept. Id and name
/// are trimmed, both required, first of a repeated id wins; an id is
/// consumed even when its name then fails, matching the Dart guard
/// order. Non-map entries arrive with `is_map` false. Declines on
/// non-ASCII text, where Dart `trim` semantics may differ.
#[flutter_rust_bridge::frb(sync)]
pub fn bot_sections_normalize_plan(
    ids: Vec<String>,
    names: Vec<String>,
    is_map: Vec<bool>,
) -> Vec<i32> {
    if ids.len() != names.len() || ids.len() != is_map.len() {
        return vec![-1];
    }
    if !ascii_only(&ids) || !ascii_only(&names) {
        return vec![-1];
    }
    let mut seen: HashSet<&str> = HashSet::new();
    let mut kept = Vec::new();
    for (index, ((id, name), map)) in ids.iter().zip(&names).zip(&is_map).enumerate() {
        if !map {
            continue;
        }
        let id = id.trim();
        if id.is_empty() || !seen.insert(id) {
            continue;
        }
        if name.trim().is_empty() {
            continue;
        }
        kept.push(index as i32);
    }
    kept
}

/// Dart `sortBotRoster`: pinned first, then newest activity, stable
/// for ties. Returns the row order. Declines on non-finite activity
/// or signed zero, where Dart `double.compareTo` differs.
#[flutter_rust_bridge::frb(sync)]
pub fn bot_roster_sort_plan(pinned: Vec<bool>, activity: Vec<f64>) -> Vec<i32> {
    if pinned.len() != activity.len()
        || activity
            .iter()
            .any(|value| !value.is_finite() || *value == 0.0)
    {
        return vec![-1];
    }
    let mut order: Vec<usize> = (0..pinned.len()).collect();
    order.sort_by(|&a, &b| {
        let pin = (pinned[b] as i32).cmp(&(pinned[a] as i32));
        if pin != std::cmp::Ordering::Equal {
            return pin;
        }
        let act = activity[b]
            .partial_cmp(&activity[a])
            .unwrap_or(std::cmp::Ordering::Equal);
        if act != std::cmp::Ordering::Equal {
            return act;
        }
        a.cmp(&b)
    });
    order.into_iter().map(|index| index as i32).collect()
}

/// Dart `groupBotsBySection`: bucket index per row, where
/// `section_ids.len()` is the loose (Unassigned) bucket. A row whose
/// section no longer exists is loose.
#[flutter_rust_bridge::frb(sync)]
pub fn bot_sections_group_plan(
    row_section_ids: Vec<String>,
    row_has_section: Vec<bool>,
    section_ids: Vec<String>,
) -> Vec<i32> {
    if row_section_ids.len() != row_has_section.len() {
        return vec![-1];
    }
    let loose = section_ids.len() as i32;
    row_section_ids
        .iter()
        .zip(&row_has_section)
        .map(|(id, has)| {
            if !has {
                return loose;
            }
            section_ids
                .iter()
                .position(|section| section == id)
                .map(|index| index as i32)
                .unwrap_or(loose)
        })
        .collect()
}

/// Dart `adoptBotSections`: flattened `[id, name, ...]` section list.
/// A known section takes its members' name once they all agree;
/// sections another device made are appended in roster order unless
/// their delete is pending. `local_names` parallels `local_ids`;
/// roster rows carry id/name only when the matching flag is set.
#[flutter_rust_bridge::frb(sync)]
pub fn bot_sections_adopt_plan(
    local_ids: Vec<String>,
    local_names: Vec<String>,
    roster_ids: Vec<String>,
    roster_has_id: Vec<bool>,
    roster_names: Vec<String>,
    roster_has_name: Vec<bool>,
    pending_deletes: Vec<String>,
) -> Option<Vec<String>> {
    if local_ids.len() != local_names.len()
        || roster_ids.len() != roster_has_id.len()
        || roster_ids.len() != roster_names.len()
        || roster_ids.len() != roster_has_name.len()
    {
        return None;
    }
    // Insertion-ordered id -> distinct member names, as in Dart.
    let mut order: Vec<&str> = Vec::new();
    let mut names: HashMap<&str, Vec<&str>> = HashMap::new();
    for index in 0..roster_ids.len() {
        if roster_has_id[index] && roster_has_name[index] {
            let id = roster_ids[index].as_str();
            let entry = names.entry(id).or_insert_with(|| {
                order.push(id);
                Vec::new()
            });
            let name = roster_names[index].as_str();
            if !entry.contains(&name) {
                entry.push(name);
            }
        }
    }
    let agreed = |id: &str| -> Option<&str> {
        match names.get(id) {
            Some(list) if list.len() == 1 => Some(list[0]),
            _ => None,
        }
    };
    let known: HashSet<&str> = local_ids.iter().map(String::as_str).collect();
    let pending: HashSet<&str> = pending_deletes.iter().map(String::as_str).collect();
    let mut out = Vec::new();
    for (id, name) in local_ids.iter().zip(&local_names) {
        out.push(id.clone());
        out.push(agreed(id).unwrap_or(name).to_string());
    }
    for id in order {
        if !known.contains(id) && !pending.contains(id) {
            out.push(id.to_string());
            out.push(names[id][0].to_string());
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn strings(values: &[&str]) -> Vec<String> {
        values.iter().map(|value| value.to_string()).collect()
    }

    #[test]
    fn normalize_keeps_first_id_and_consumes_failed_name() {
        let plan = bot_sections_normalize_plan(
            strings(&[" a ", "a", "b", "b", "", "c"]),
            strings(&["Alpha", "Again", " ", "Beta", "NoId", "Gamma"]),
            vec![true, true, true, true, true, false],
        );
        // b's first entry consumes the id despite the blank name.
        assert_eq!(plan, vec![0]);
        assert_eq!(
            bot_sections_normalize_plan(strings(&["é"]), strings(&["E"]), vec![true]),
            vec![-1]
        );
    }

    #[test]
    fn sort_pinned_then_activity_stable() {
        assert_eq!(
            bot_roster_sort_plan(
                vec![false, true, false, true],
                vec![10.0, 1.0, 10.0, 5.0]
            ),
            vec![3, 1, 0, 2]
        );
        assert_eq!(
            bot_roster_sort_plan(vec![false], vec![f64::NAN]),
            vec![-1]
        );
    }

    #[test]
    fn group_unknown_section_is_loose() {
        assert_eq!(
            bot_sections_group_plan(
                strings(&["s1", "gone", ""]),
                vec![true, true, false],
                strings(&["s1", "s2"]),
            ),
            vec![0, 2, 2]
        );
    }

    #[test]
    fn adopt_agreed_name_and_appends_unknown() {
        let plan = bot_sections_adopt_plan(
            strings(&["s1"]),
            strings(&["Old"]),
            strings(&["s1", "s2", "s3", "s2"]),
            vec![true; 4],
            strings(&["New", "Two", "Three", "Dos"]),
            vec![true; 4],
            strings(&["s3"]),
        );
        assert_eq!(
            plan,
            Some(strings(&["s1", "New", "s2", "Two"]))
        );
    }
}
