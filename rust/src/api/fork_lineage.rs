//! Fork lineage flatten plan.
//!
//! Dart keeps the ForkMark rows and the original flattenForks as
//! fallback. Only the ordering decision moves: compression
//! collapse winners, parent nesting, recency sorts, DFS emit.

use std::collections::{HashMap, HashSet};

fn trimmed(value: &str) -> Option<&str> {
    let text = value.trim();
    if text.is_empty() {
        None
    } else {
        Some(text)
    }
}

struct Row<'a> {
    id: &'a str,
    parent: Option<&'a str>,
    branched: Option<&'a str>,
    reset: Option<&'a str>,
    root: Option<&'a str>,
    profile: Option<&'a str>,
    recency: f64,
}

impl Row<'_> {
    fn fork_parent(&self) -> Option<&str> {
        if self.reset.is_some() {
            return None;
        }
        self.branched.or(self.parent)
    }
    fn key(&self) -> (&str, &str) {
        (
            self.profile.unwrap_or("default"),
            self.root.unwrap_or(self.id),
        )
    }
}

/// Flatten plan as triples of index, depth, parent index (-1 for
/// none), or a lone -1 to decline to the Dart original. Fields are
/// flattened six per row: id, parent, branched, reset, root,
/// profile, with empty meaning absent. Declines non-ASCII fields
/// (Dart trim is Unicode), non-finite recency, duplicate session
/// ids after collapse, and exact recency ties in any sort (Dart
/// List.sort is not stable).
#[flutter_rust_bridge::frb(sync)]
pub fn fork_flatten_plan(fields: Vec<String>, recency: Vec<f64>) -> Vec<i32> {
    let decline = vec![-1];
    if fields.len() % 6 != 0 || fields.len() / 6 != recency.len() {
        return decline;
    }
    if fields.iter().any(|f| !f.is_ascii()) || recency.iter().any(|r| !r.is_finite()) {
        return decline;
    }
    // Dart key is the string "profile::root"; a ":" inside a
    // profile/root/id could collide across different tuples, so
    // decline those rows to the Dart original unchanged.
    if fields
        .chunks(6)
        .any(|f| f[0].contains(':') || f[4].contains(':') || f[5].contains(':'))
    {
        return decline;
    }
    let rows: Vec<Row> = fields
        .chunks(6)
        .zip(recency.iter())
        .map(|(f, r)| Row {
            id: &f[0],
            parent: trimmed(&f[1]),
            branched: trimmed(&f[2]),
            reset: trimmed(&f[3]),
            root: trimmed(&f[4]),
            profile: trimmed(&f[5]),
            recency: *r,
        })
        .collect();

    // Collapse compression lineages: group by key in insertion
    // order, winner is the best score (continued rows sink).
    let keys: Vec<(&str, &str)> = rows.iter().map(|row| row.key()).collect();
    let mut group_index: HashMap<(&str, &str), usize> = HashMap::new();
    let mut groups: Vec<Vec<usize>> = Vec::new();
    for (i, key) in keys.iter().enumerate() {
        match group_index.get(key) {
            Some(&g) => groups[g].push(i),
            None => {
                group_index.insert(*key, groups.len());
                groups.push(vec![i]);
            }
        }
    }
    let sessions: Vec<usize> = if groups.len() == rows.len() {
        (0..rows.len()).collect()
    } else {
        let mut winners: HashSet<usize> = HashSet::new();
        for group in &groups {
            let continued: HashSet<Option<&str>> =
                group.iter().map(|&i| rows[i].parent).collect();
            let score = |i: usize| {
                if continued.contains(&Some(rows[i].id)) {
                    f64::NEG_INFINITY
                } else {
                    rows[i].recency
                }
            };
            let mut best = group[0];
            for &i in &group[1..] {
                if score(i) > score(best) {
                    best = i;
                }
            }
            winners.insert(best);
        }
        (0..rows.len()).filter(|i| winners.contains(i)).collect()
    };

    if sessions.len() < 2 {
        return sessions.iter().flat_map(|&i| [i as i32, 0, -1]).collect();
    }
    let mut ids: HashSet<&str> = HashSet::new();
    if sessions.iter().any(|&i| !ids.insert(rows[i].id)) {
        return decline;
    }

    let mut by_visible: HashMap<&str, usize> = HashMap::new();
    for &i in &sessions {
        by_visible.insert(rows[i].id, i);
        if let Some(root) = rows[i].root {
            by_visible.insert(root, i);
        }
    }
    let mut survivor: HashMap<(&str, &str), usize> = HashMap::new();
    for &i in &sessions {
        survivor.insert(keys[i], i);
    }
    for (row, key) in rows.iter().zip(keys.iter()) {
        if let Some(&s) = survivor.get(key) {
            by_visible.entry(row.id).or_insert(s);
        }
    }

    let mut children: HashMap<&str, Vec<usize>> = HashMap::new();
    let mut parent_of: HashMap<&str, &str> = HashMap::new();
    for &i in &sessions {
        let Some(parent_id) = rows[i].fork_parent() else {
            continue;
        };
        let Some(&parent) = by_visible.get(parent_id) else {
            continue;
        };
        if keys[parent] == keys[i] {
            continue;
        }
        parent_of.insert(rows[i].id, rows[parent].id);
        children.entry(rows[parent].id).or_default().push(i);
    }
    for siblings in children.values_mut() {
        let mut seen: HashSet<u64> = HashSet::new();
        for &i in siblings.iter() {
            if !seen.insert(rows[i].recency.to_bits()) {
                return decline;
            }
        }
        siblings.sort_by(|&a, &b| rows[b].recency.total_cmp(&rows[a].recency));
    }

    let mut roots: Vec<usize> = sessions
        .iter()
        .copied()
        .filter(|&i| !parent_of.contains_key(rows[i].id))
        .collect();
    let mut group_scores: Vec<f64> = rows.iter().map(|row| row.recency).collect();
    for &i in &sessions {
        if let Some(kids) = children.get(rows[i].id) {
            for &kid in kids {
                if rows[kid].recency > group_scores[i] {
                    group_scores[i] = rows[kid].recency;
                }
            }
        }
    }
    let mut seen: HashSet<u64> = HashSet::new();
    for &i in &roots {
        if !seen.insert(group_scores[i].to_bits()) {
            return decline;
        }
    }
    roots.sort_by(|&a, &b| group_scores[b].total_cmp(&group_scores[a]));

    #[allow(clippy::too_many_arguments)]
    fn emit<'a>(
        i: usize,
        depth: i32,
        rows: &[Row<'a>],
        children: &HashMap<&str, Vec<usize>>,
        parent_of: &HashMap<&str, &str>,
        by_id: &HashMap<&str, usize>,
        seen: &mut HashSet<&'a str>,
        out: &mut Vec<i32>,
    ) {
        if !seen.insert(rows[i].id) {
            return;
        }
        let parent_index = parent_of
            .get(rows[i].id)
            .and_then(|pid| by_id.get(pid))
            .map(|&p| p as i32)
            .unwrap_or(-1);
        out.extend_from_slice(&[i as i32, depth, parent_index]);
        if let Some(kids) = children.get(rows[i].id) {
            for &kid in kids {
                emit(kid, depth + 1, rows, children, parent_of, by_id, seen, out);
            }
        }
    }
    let by_id: HashMap<&str, usize> = sessions.iter().map(|&i| (rows[i].id, i)).collect();
    let mut out: Vec<i32> = Vec::new();
    let mut seen_ids: HashSet<&str> = HashSet::new();
    for &root in &roots {
        emit(
            root,
            0,
            &rows,
            &children,
            &parent_of,
            &by_id,
            &mut seen_ids,
            &mut out,
        );
    }
    for &i in &sessions {
        emit(
            i,
            0,
            &rows,
            &children,
            &parent_of,
            &by_id,
            &mut seen_ids,
            &mut out,
        );
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fields(rows: &[(&str, &str, &str, &str, &str, &str)]) -> Vec<String> {
        rows.iter()
            .flat_map(|r| [r.0, r.1, r.2, r.3, r.4, r.5])
            .map(String::from)
            .collect()
    }

    #[test]
    fn fork_flatten_plan_matches_dart() {
        // Empty and single.
        assert_eq!(fork_flatten_plan(vec![], vec![]), Vec::<i32>::new());
        assert_eq!(
            fork_flatten_plan(fields(&[("a", "", "", "", "", "")]), vec![1.0]),
            vec![0, 0, -1]
        );
        // Fork nests under parent; reset stays top level; roots by
        // group recency (parent group wins via child).
        let plan = fork_flatten_plan(
            fields(&[
                ("p", "", "", "", "", ""),
                ("c", "p", "p", "", "", ""),
                ("r", "p", "", "p", "", ""),
                ("z", "", "", "", "", ""),
            ]),
            vec![1.0, 9.0, 5.0, 3.0],
        );
        assert_eq!(plan, vec![0, 0, -1, 1, 1, 0, 2, 0, -1, 3, 0, -1]);
        // Compression siblings collapse to the newest uncontinued.
        let plan = fork_flatten_plan(
            fields(&[
                ("a", "", "", "", "root", ""),
                ("b", "a", "", "", "root", ""),
                ("x", "", "", "", "", ""),
            ]),
            vec![1.0, 2.0, 0.5],
        );
        assert_eq!(plan, vec![1, 0, -1, 2, 0, -1]);
        // Declines: tie, non-ASCII, non-finite.
        assert_eq!(
            fork_flatten_plan(
                fields(&[("a", "", "", "", "", ""), ("b", "", "", "", "", "")]),
                vec![1.0, 1.0]
            ),
            vec![-1]
        );
        assert_eq!(
            fork_flatten_plan(
                fields(&[("é", "", "", "", "", ""), ("b", "", "", "", "", "")]),
                vec![1.0, 2.0]
            ),
            vec![-1]
        );
        assert_eq!(
            fork_flatten_plan(
                fields(&[("a", "", "", "", "", ""), ("b", "", "", "", "", "")]),
                vec![f64::NAN, 2.0]
            ),
            vec![-1]
        );
        // ":" in profile/root declines to the Dart string key.
        assert_eq!(
            fork_flatten_plan(
                fields(&[
                    ("a", "", "", "", "b", "x:"),
                    ("b", "", "", "", "b", "x"),
                ]),
                vec![1.0, 2.0]
            ),
            vec![-1]
        );
        // Same root, different profiles: no collapse across profiles.
        let plan = fork_flatten_plan(
            fields(&[
                ("a", "", "", "", "root", "p1"),
                ("b", "a", "", "", "root", "p2"),
                ("x", "", "", "", "", ""),
            ]),
            vec![1.0, 2.0, 0.5],
        );
        assert_eq!(plan, vec![0, 0, -1, 1, 1, 0, 2, 0, -1]);
    }
}
