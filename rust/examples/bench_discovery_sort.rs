//! Old discovery_sort_plan (keys Vec<String> to_ascii_lowercase alloc N)
//! vs shipped in-place make_ascii_lowercase. ABBA30, clone outside
//! timing, seed 20261225.
//! Gate n=10000 <=-10% wins>=20/30, n=1000 <=-10%, n=256 <=+5%.
//! Run: cargo run --release --example bench_discovery_sort
use ares_rust::bench_discovery_sort_plan as new_plan;
use std::hint::black_box;
use std::time::Instant;

fn old_plan(names: Vec<String>) -> Vec<i32> {
    if names.iter().any(|n| !n.is_ascii()) {
        return vec![-1];
    }
    let keys: Vec<String> = names.iter().map(|n| n.to_ascii_lowercase()).collect();
    let mut idx: Vec<i32> = (0..names.len() as i32).collect();
    idx.sort_by(|&a, &b| keys[a as usize].cmp(&keys[b as usize]));
    if idx
        .windows(2)
        .any(|w| keys[w[0] as usize] == keys[w[1] as usize])
    {
        return vec![-1];
    }
    idx
}

fn fixture(n: usize) -> Vec<String> {
    let mut state: u64 = 20261225;
    let mut next = move || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    let stems = ["Alpha", "beta", "Gamma", "delta", "Epsilon", "zeta", "Theta", "iota"];
    let mut names: Vec<String> = (0..n)
        .map(|i| format!("{}-project-{:06}", stems[i % stems.len()], i))
        .collect();
    for i in (1..n).rev() {
        let j = (next() % (i as u64 + 1)) as usize;
        names.swap(i, j);
    }
    names
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    for n in [256usize, 1000, 10000] {
        let names = fixture(n);
        let a = old_plan(names.clone());
        let b = new_plan(names.clone());
        assert_eq!(a, b, "output differ n={n}");
        assert_ne!(a, vec![-1], "declined n={n}");
        let iters = if n >= 10000 {
            50
        } else if n >= 1000 {
            200
        } else {
            1000
        };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |new: bool| -> u128 {
                let inputs: Vec<_> = (0..iters).map(|_| names.clone()).collect();
                let t = Instant::now();
                for input in inputs {
                    black_box(if new { new_plan(input) } else { old_plan(input) });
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
            "n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out_len={}",
            (nw as f64 / o as f64 - 1.0) * 100.0,
            a.len()
        );
    }
}
