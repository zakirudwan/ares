//! Old fork_flatten_plan (format! key + linear grouping) vs shipped
//! precompute. ABBA30, clone outside timing, seed 20261225.
//! Gate n=10000 <=-30% wins>=24/30, n=1000 <=-20%, n=256 <=+5%.
//! Run: cargo run --release --example bench_fork_lineage
use ares_rust::bench_fork_flatten_plan as new_plan;
use std::collections::{HashMap, HashSet};
use std::hint::black_box;
use std::time::Instant;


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
    fn key(&self) -> String {
        format!(
            "{}::{}",
            self.profile.unwrap_or("default"),
            self.root.unwrap_or(self.id)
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
fn old_plan(fields: Vec<String>, recency: Vec<f64>) -> Vec<i32> {
    let decline = vec![-1];
    if fields.len() % 6 != 0 || fields.len() / 6 != recency.len() {
        return decline;
    }
    if fields.iter().any(|f| !f.is_ascii()) || recency.iter().any(|r| !r.is_finite()) {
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
    let mut group_keys: Vec<String> = Vec::new();
    let mut groups: Vec<Vec<usize>> = Vec::new();
    for (i, row) in rows.iter().enumerate() {
        let key = row.key();
        match group_keys.iter().position(|k| *k == key) {
            Some(g) => groups[g].push(i),
            None => {
                group_keys.push(key);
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
    let mut survivor: HashMap<String, usize> = HashMap::new();
    for &i in &sessions {
        survivor.insert(rows[i].key(), i);
    }
    for row in &rows {
        if let Some(&s) = survivor.get(&row.key()) {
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
        if rows[parent].key() == rows[i].key() {
            continue;
        }
        parent_of.insert(rows[i].id, rows[parent].id);
        children.entry(rows[parent].id).or_default().push(i);
    }
    for siblings in children.values_mut() {
        let mut seen: Vec<u64> = Vec::new();
        for &i in siblings.iter() {
            if seen.contains(&rows[i].recency.to_bits()) {
                return decline;
            }
            seen.push(rows[i].recency.to_bits());
        }
        siblings.sort_by(|&a, &b| rows[b].recency.total_cmp(&rows[a].recency));
    }

    let mut roots: Vec<usize> = sessions
        .iter()
        .copied()
        .filter(|&i| !parent_of.contains_key(rows[i].id))
        .collect();
    let group_score = |i: usize| {
        let mut max = rows[i].recency;
        if let Some(kids) = children.get(rows[i].id) {
            for &kid in kids {
                if rows[kid].recency > max {
                    max = rows[kid].recency;
                }
            }
        }
        max
    };
    let mut seen: Vec<u64> = Vec::new();
    for &i in &roots {
        if seen.contains(&group_score(i).to_bits()) {
            return decline;
        }
        seen.push(group_score(i).to_bits());
    }
    roots.sort_by(|&a, &b| group_score(b).total_cmp(&group_score(a)));

    #[allow(clippy::too_many_arguments)]
    fn emit(
        i: usize,
        depth: i32,
        rows: &[Row],
        children: &HashMap<&str, Vec<usize>>,
        parent_of: &HashMap<&str, &str>,
        by_id: &HashMap<&str, usize>,
        seen: &mut HashSet<String>,
        out: &mut Vec<i32>,
    ) {
        if !seen.insert(rows[i].id.to_string()) {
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
    let mut seen_ids: HashSet<String> = HashSet::new();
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


fn fixture(n: usize) -> (Vec<String>, Vec<f64>) {
    let mut state: u64 = 20261225;
    let mut next = move || { state ^= state << 13; state ^= state >> 7; state ^= state << 17; state };
    let mut rec: Vec<f64> = (0..n).map(|i| i as f64 + 1.0).collect();
    for i in (1..n).rev() { let j = (next() % (i as u64 + 1)) as usize; rec.swap(i, j); }
    let mut fields: Vec<String> = Vec::with_capacity(n * 6);
    let profiles = ["", "work", "play"];
    for i in 0..n {
        let id = format!("sess-{i:06}");
        let (parent, branched, reset, root) = match i % 20 {
            11..=15 if i >= 20 => { let p = format!("sess-{:06}", i - 11); (p.clone(), p, String::new(), String::new()) }
            16..=19 => { let r = format!("root-{:06}", i - (i % 20) + 16); let p = if i % 20 == 16 { String::new() } else { format!("sess-{:06}", i - 1) }; (p, String::new(), String::new(), r) }
            _ => (String::new(), String::new(), String::new(), String::new()),
        };
        fields.extend([id, parent, branched, reset, root, profiles[i % 3].to_string()]);
    }
    (fields, rec)
}
fn median(mut v: Vec<u128>) -> u128 { v.sort(); v[v.len() / 2] }
fn main() {
    for n in [256usize, 1000, 10000] {
        let (fields, rec) = fixture(n);
        let a = old_plan(fields.clone(), rec.clone());
        let b = new_plan(fields.clone(), rec.clone());
        assert_eq!(a, b, "output differ n={n}");
        assert_ne!(a, vec![-1], "declined n={n}");
        let iters = if n >= 10000 { 20 } else if n >= 1000 { 100 } else { 400 };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |new: bool| -> u128 {
                let inputs: Vec<_> = (0..iters).map(|_| (fields.clone(), rec.clone())).collect();
                let t = Instant::now();
                for (f, r) in inputs { black_box(if new { new_plan(f, r) } else { old_plan(f, r) }); }
                t.elapsed().as_nanos() / iters as u128
            };
            let o1 = run(false); let n1 = run(true); let n2 = run(true); let o2 = run(false);
            let (o, nw) = ((o1 + o2) / 2, (n1 + n2) / 2);
            if nw < o { wins += 1; }
            olds.push(o); news.push(nw);
        }
        let (o, nw) = (median(olds), median(news));
        println!("n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out_len={}", (nw as f64 / o as f64 - 1.0) * 100.0, a.len());
    }
}
