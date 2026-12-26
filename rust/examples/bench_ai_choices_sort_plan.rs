//! Bench integrate44: ai_choices_sort_plan precomputed recommended flags.
//! Old shape inline (2 to_ascii_lowercase allocs per sort comparison),
//! new shipped. ABBA30, clone outside timing, seed 20261225 fixture.
//! Run: cargo run --release --example bench_ai_choices_sort_plan
use ares_rust::bench_ai_choices_sort_plan as new_plan;
use std::time::Instant;

fn old_plan(providers: Vec<String>, models: Vec<String>) -> Vec<i32> {
    if providers.len() != models.len()
        || providers.iter().chain(models.iter()).any(|s| !s.is_ascii())
    {
        return vec![-1];
    }
    let mut idx: Vec<usize> = (0..providers.len()).collect();
    idx.sort_by(|&a, &b| {
        let rec = |i: usize| models[i].to_ascii_lowercase().contains("gpt-oss-20b");
        rec(b)
            .cmp(&rec(a))
            .then_with(|| providers[a].cmp(&providers[b]))
            .then_with(|| models[a].cmp(&models[b]))
    });
    idx.into_iter().map(|i| i as i32).collect()
}
fn fixture(n: usize) -> (Vec<String>, Vec<String>) {
    let mut s: u64 = 20261225;
    let mut rnd = move || {
        s ^= s << 13;
        s ^= s >> 7;
        s ^= s << 17;
        s
    };
    let mk = |len: usize, rnd: &mut dyn FnMut() -> u64| -> String {
        (0..len)
            .map(|_| {
                let v = (rnd() % 52) as u8;
                if v < 26 {
                    (b'a' + v) as char
                } else {
                    (b'A' + v - 26) as char
                }
            })
            .collect()
    };
    let providers: Vec<String> = (0..n).map(|_| mk(12, &mut rnd)).collect();
    let models: Vec<String> = (0..n)
        .map(|i| {
            if i % 100 == 0 {
                format!("{}GPT-OSS-20B{}", mk(6, &mut rnd), mk(7, &mut rnd))
            } else {
                mk(24, &mut rnd)
            }
        })
        .collect();
    (providers, models)
}
fn median(v: &[u128]) -> u128 {
    let mut s = v.to_vec();
    s.sort_unstable();
    s[s.len() / 2]
}
fn p95(v: &[u128]) -> u128 {
    let mut s = v.to_vec();
    s.sort_unstable();
    s[((s.len() * 95) / 100).saturating_sub(1)]
}
fn main() {
    println!("bench ai_choices_sort_plan rounds=30 ABBA clone-outside-timing seed=20261225");
    for n in [0usize, 1, 256, 1000, 10000] {
        let (providers, models) = fixture(n);
        let oc = old_plan(providers.clone(), models.clone());
        let nc = new_plan(providers.clone(), models.clone());
        assert_eq!(oc, nc, "plan mismatch n={n}");
        let checksum: i64 = oc.iter().map(|&i| i as i64).sum();
        let mut old_s = Vec::new();
        let mut new_s = Vec::new();
        let mut wins = 0;
        for round in 0..30 {
            let (op, om) = (providers.clone(), models.clone());
            let (np, nm) = (providers.clone(), models.clone());
            let (mut o, mut nw) = (0u128, 0u128);
            if round % 2 == 0 {
                let t = Instant::now();
                std::hint::black_box(old_plan(op, om));
                o = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(new_plan(np, nm));
                nw = t.elapsed().as_nanos();
            } else {
                let t = Instant::now();
                std::hint::black_box(new_plan(np, nm));
                nw = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(old_plan(op, om));
                o = t.elapsed().as_nanos();
            }
            if nw < o {
                wins += 1;
            }
            old_s.push(o);
            new_s.push(nw);
        }
        let (om, nm) = (median(&old_s), median(&new_s));
        let pct = if om > 0 {
            (nm as f64 - om as f64) / om as f64 * 100.0
        } else {
            0.0
        };
        println!("n={n} old_median={om}ns new_median={nm}ns delta={pct:.2}% old_p95={} new_p95={} wins={wins}/30 checksum={checksum}", p95(&old_s), p95(&new_s));
    }
}
