//! Old history_merge_plan (linear-find dedup O(n*u)) vs shipped
//! adaptive dedup (find while <=64 unique, push + sort_unstable
//! later-wins past that). ABBA30, clone outside timing, seed 20261225.
//! Gate sparse n=10000 <=-30% wins>=24/30, n=1000 <=-10% wins>=20,
//! n=256 <=+5%; dense guardrail <=+5%.
//! Run: cargo run --release --example bench_history_merge
use ares_rust::bench_history_merge_plan as new_plan;
use std::hint::black_box;
use std::time::Instant;

const LIMIT: f64 = 9_007_199_254_740_992.0;

fn exact(v: f64) -> bool {
    v.is_finite() && v.abs() <= LIMIT
}

fn old_plan(
    ids: Vec<f64>,
    has: Vec<bool>,
    newer_start: i32,
    has_cut: bool,
    cut_from: f64,
    cut_through: f64,
) -> Vec<i32> {
    if ids.len() != has.len()
        || newer_start < 0
        || usize::try_from(newer_start).map_or(true, |s| s > ids.len())
        || (has_cut && (!exact(cut_from) || !exact(cut_through)))
    {
        return vec![-2];
    }
    let mut by_id: Vec<(i64, i32)> = Vec::new();
    for (i, (&id, &present)) in ids.iter().zip(&has).enumerate() {
        if !present {
            continue;
        }
        if !exact(id) {
            return vec![-2];
        }
        if has_cut && id >= cut_from && id <= cut_through {
            continue;
        }
        let key = id as i64;
        let idx = i as i32;
        if let Some(slot) = by_id.iter_mut().find(|(k, _)| *k == key) {
            slot.1 = idx;
        } else {
            by_id.push((key, idx));
        }
    }
    by_id.sort_by_key(|(k, _)| *k);
    let mut out: Vec<i32> = by_id.into_iter().map(|(_, i)| i).collect();
    out.push(-1);
    let start = usize::try_from(newer_start).unwrap_or(0);
    for (i, &present) in has.iter().enumerate().skip(start) {
        if !present {
            out.push(i as i32);
        }
    }
    out
}

fn fixture(n: usize, dense: bool) -> (Vec<f64>, Vec<bool>) {
    let mut state: u64 = 20261225;
    let mut next = move || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    if dense {
        let ids: Vec<f64> = (0..n).map(|i| (i % 8) as f64).collect();
        return (ids, vec![true; n]);
    }
    // Sparse: 95% unique ids shuffled deterministically, 5% tail
    // duplicates overwriting early ids (later-wins in the output).
    let unique = n * 95 / 100;
    let mut ids: Vec<f64> = (0..unique).map(|i| i as f64).collect();
    for i in (1..unique).rev() {
        let j = (next() % (i as u64 + 1)) as usize;
        ids.swap(i, j);
    }
    while ids.len() < n {
        let dup = ids[(next() % unique.max(1) as u64) as usize];
        ids.push(dup);
    }
    (ids, vec![true; n])
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    // Guardrail: fractional-key later-wins + decline identical.
    for (ids, has) in [
        (vec![1.5, 1.9, -1.5, -1.9], vec![true; 4]),
        (vec![f64::INFINITY, 1.0], vec![true, true]),
    ] {
        let n = ids.len() as i32;
        assert_eq!(
            old_plan(ids.clone(), has.clone(), n, false, 0.0, 0.0),
            new_plan(ids, has, n, false, 0.0, 0.0)
        );
    }
    for dense in [false, true] {
        for n in [256usize, 1000, 10000] {
            let (ids, has) = fixture(n, dense);
            let start = (n / 2) as i32;
            let a = old_plan(ids.clone(), has.clone(), start, false, 0.0, 0.0);
            let b = new_plan(ids.clone(), has.clone(), start, false, 0.0, 0.0);
            assert_eq!(a, b, "output differ dense={dense} n={n}");
            let iters = if n >= 10000 {
                20
            } else if n >= 1000 {
                200
            } else {
                1000
            };
            let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
            for _ in 0..30 {
                let run = |new: bool| -> u128 {
                    let inputs: Vec<(Vec<f64>, Vec<bool>)> =
                        (0..iters).map(|_| (ids.clone(), has.clone())).collect();
                    let t = Instant::now();
                    for (i2, h2) in inputs {
                        black_box(if new {
                            new_plan(i2, h2, start, false, 0.0, 0.0)
                        } else {
                            old_plan(i2, h2, start, false, 0.0, 0.0)
                        });
                    }
                    t.elapsed().as_nanos() / iters as u128
                };
                let o1 = run(false);
                let n1 = run(true);
                let n2 = run(true);
                let o2 = run(false);
                let (o, nw) = ((o1 + o2) / 2, (n1 + n2) / 2);
                if nw < o {
                    wins += 1;
                }
                olds.push(o);
                news.push(nw);
            }
            let (o, nw) = (median(olds), median(news));
            println!(
                "{} n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out_len={}",
                if dense { "dense" } else { "sparse" },
                (nw as f64 / o as f64 - 1.0) * 100.0,
                a.len()
            );
        }
    }
}
