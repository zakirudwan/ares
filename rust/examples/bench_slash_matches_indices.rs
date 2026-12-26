//! Old shape inline (1+2N to_ascii_lowercase allocs), new shipped
//! slash_matches_indices (in-place). ABBA30, clone outside timing,
//! seed 20261225, limit 8. Gate sparse q=zzq; prefix-heavy q=a reported.
//! Run: cargo run --release --example bench_slash_matches_indices
use ares_rust::bench_slash_matches_indices as new_fn;
use std::time::Instant;

fn old_fn(names: Vec<String>, query: String, limit: i32) -> Vec<i32> {
    if limit < 0 || !query.is_ascii() || names.iter().any(|n| !n.is_ascii()) {
        return vec![-1];
    }
    let q = query.to_ascii_lowercase();
    let mut out: Vec<i32> = Vec::new();
    if q.is_empty() {
        for i in 0..names.len().min(limit as usize) {
            out.push(i as i32);
        }
        return out;
    }
    for pass in 0..2 {
        for (i, n) in names.iter().enumerate() {
            let lower = n.to_ascii_lowercase();
            let hit = if pass == 0 {
                lower.starts_with(&q)
            } else {
                !lower.starts_with(&q) && lower.contains(&q)
            };
            if hit {
                out.push(i as i32);
            }
        }
    }
    out.truncate(limit as usize);
    out
}
fn fixture(n: usize) -> Vec<String> {
    let mut s: u64 = 20261225;
    let mut rnd = move || {
        s ^= s << 13;
        s ^= s >> 7;
        s ^= s << 17;
        s
    };
    (0..n)
        .map(|i| {
            let len = 6 + (rnd() % 15) as usize;
            let mut k: String = (0..len)
                .map(|_| {
                    let c = (b'a' + (rnd() % 26) as u8) as char;
                    if rnd() % 3 == 0 {
                        c.to_ascii_uppercase()
                    } else {
                        c
                    }
                })
                .collect();
            if i % 89 == 0 {
                k.insert_str(0, "aZzq");
            }
            k
        })
        .collect()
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
fn run(label: &str, q: &str) {
    println!("scenario={label} q={q} limit=8 rounds=30 ABBA clone-outside-timing seed=20261225");
    for n in [0usize, 1, 256, 1000, 10000] {
        let input = fixture(n);
        let oc = old_fn(input.clone(), q.into(), 8);
        let nc = new_fn(input.clone(), q.into(), 8);
        assert_eq!(oc, nc, "output mismatch n={n}");
        let checksum: i64 = oc.iter().map(|&x| x as i64 + 1).sum();
        let (mut old_s, mut new_s, mut wins) = (Vec::new(), Vec::new(), 0);
        for round in 0..30 {
            let (oi, ni) = (input.clone(), input.clone());
            let (mut o, mut nw) = (0u128, 0u128);
            if round % 2 == 0 {
                let t = Instant::now();
                std::hint::black_box(old_fn(oi, q.into(), 8));
                o = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(new_fn(ni, q.into(), 8));
                nw = t.elapsed().as_nanos();
            } else {
                let t = Instant::now();
                std::hint::black_box(new_fn(ni, q.into(), 8));
                nw = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(old_fn(oi, q.into(), 8));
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
fn main() {
    run("sparse-gate", "zzq");
    run("prefix-heavy-report", "a");
}
