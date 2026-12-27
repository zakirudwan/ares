//! Old session_sort_plan (O(n^2) full-tie pair scan before sort)
//! vs shipped sort + windows(2) tie scan. ABBA30, clone outside
//! timing, seed 20261225.
//! Gate n=10000 <=-30% wins>=24/30, n=1000 <=-10%, n=256 <=+5%.
//! Run: cargo run --release --example bench_session_sort
use ares_rust::bench_session_sort_plan as new_plan;
use std::hint::black_box;
use std::time::Instant;

type Input = (Vec<bool>, Vec<f64>, Vec<f64>);

fn old_plan(sort_code: i32, has_value: Vec<bool>, values: Vec<f64>, last_active: Vec<f64>) -> Vec<i32> {
    let n = values.len();
    if !(0..=4).contains(&sort_code)
        || has_value.len() != n
        || last_active.len() != n
        || last_active.iter().any(|v| !v.is_finite())
        || values
            .iter()
            .zip(has_value.iter())
            .any(|(v, has)| *has && !v.is_finite())
    {
        return vec![-1];
    }
    if sort_code == 0 {
        return (0..n as i32).collect();
    }
    for i in 0..n {
        for j in (i + 1)..n {
            let same_value = has_value[i] == has_value[j]
                && (!has_value[i] || values[i] == values[j]);
            if same_value && last_active[i] == last_active[j] {
                return vec![-1];
            }
        }
    }
    let mut idx: Vec<usize> = (0..n).collect();
    idx.sort_by(|&a, &b| {
        let ord = match (has_value[a], has_value[b]) {
            (false, false) => std::cmp::Ordering::Equal,
            (false, true) => std::cmp::Ordering::Greater,
            (true, false) => std::cmp::Ordering::Less,
            (true, true) => values[b]
                .partial_cmp(&values[a])
                .unwrap_or(std::cmp::Ordering::Equal),
        };
        ord.then_with(|| {
            last_active[b]
                .partial_cmp(&last_active[a])
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });
    idx.into_iter().map(|i| i as i32).collect()
}

fn fixture(n: usize) -> Input {
    let mut state: u64 = 20261225;
    let mut next = move || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    // Distinct values and last_active (no full ties), ~15% missing,
    // shuffled so the sort does real work.
    let mut rows: Vec<(bool, f64, f64)> = (0..n)
        .map(|i| (i % 20 >= 3, (i as f64) * 1.5 + 0.25, 1_700_000_000.0 + i as f64))
        .collect();
    for i in (1..n).rev() {
        let j = (next() % (i as u64 + 1)) as usize;
        rows.swap(i, j);
    }
    (
        rows.iter().map(|r| r.0).collect(),
        rows.iter().map(|r| r.1).collect(),
        rows.iter().map(|r| r.2).collect(),
    )
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    // Guardrail: full tie at the end declines identically.
    let (mut h, mut v, mut l) = fixture(64);
    h[63] = h[0];
    v[63] = v[0];
    l[63] = l[0];
    assert_eq!(
        old_plan(3, h.clone(), v.clone(), l.clone()),
        new_plan(3, h, v, l)
    );
    for n in [256usize, 1000, 10000] {
        let input = fixture(n);
        let a = old_plan(3, input.0.clone(), input.1.clone(), input.2.clone());
        let b = new_plan(3, input.0.clone(), input.1.clone(), input.2.clone());
        assert_eq!(a, b, "output differ n={n}");
        assert_ne!(a, vec![-1], "declined n={n}");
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
                let inputs: Vec<Input> = (0..iters).map(|_| input.clone()).collect();
                let t = Instant::now();
                for (h, v, l) in inputs {
                    black_box(if new {
                        new_plan(3, h, v, l)
                    } else {
                        old_plan(3, h, v, l)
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
            "n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out_len={}",
            (nw as f64 / o as f64 - 1.0) * 100.0,
            a.len()
        );
    }
}
