//! Bench integrate43: filter_resume_indices in-place lowercase.
//! Old shape inline (3 to_ascii_lowercase allocs/row worst case),
//! new shipped. ABBA30, clone outside timing, seed 20261225 fixture.
//! Run: cargo run --release --example bench_filter_resume_indices
use ares_rust::bench_filter_resume_indices as new_filter;
use std::time::Instant;

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}
fn old_filter(
    ids: Vec<String>,
    titles: Vec<String>,
    previews: Vec<String>,
    query: String,
) -> Vec<i32> {
    if ids.len() != titles.len() || ids.len() != previews.len() {
        return vec![-1];
    }
    if !query.is_ascii()
        || ids
            .iter()
            .chain(&titles)
            .chain(&previews)
            .any(|s| !s.is_ascii())
    {
        return vec![-1];
    }
    let needle = trim_ascii(&query).to_ascii_lowercase();
    if needle.is_empty() {
        return (0..ids.len() as i32).collect();
    }
    (0..ids.len())
        .filter(|&i| {
            ids[i].to_ascii_lowercase().contains(&needle)
                || titles[i].to_ascii_lowercase().contains(&needle)
                || previews[i].to_ascii_lowercase().contains(&needle)
        })
        .map(|i| i as i32)
        .collect()
}
fn fixture(n: usize) -> (Vec<String>, Vec<String>, Vec<String>) {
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
    let ids: Vec<String> = (0..n).map(|_| mk(12, &mut rnd)).collect();
    let titles: Vec<String> = (0..n).map(|_| mk(32, &mut rnd)).collect();
    let previews: Vec<String> = (0..n).map(|_| mk(80, &mut rnd)).collect();
    (ids, titles, previews)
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
    println!("bench filter_resume_indices rounds=30 ABBA clone-outside-timing seed=20261225");
    for n in [0usize, 1, 256, 1000, 10000] {
        let (ids, titles, previews) = fixture(n);
        let query = "zzzzqq".to_string(); // no-match worst case
        let oc = old_filter(ids.clone(), titles.clone(), previews.clone(), query.clone());
        let nc = new_filter(ids.clone(), titles.clone(), previews.clone(), query.clone());
        assert_eq!(oc, nc, "checksum mismatch n={n}");
        let mut old_s = Vec::new();
        let mut new_s = Vec::new();
        let mut wins = 0;
        for round in 0..30 {
            let (oi, ot, op) = (ids.clone(), titles.clone(), previews.clone());
            let (ni, nt, np) = (ids.clone(), titles.clone(), previews.clone());
            let (mut o, mut nw) = (0u128, 0u128);
            if round % 2 == 0 {
                let t = Instant::now();
                std::hint::black_box(old_filter(oi, ot, op, query.clone()));
                o = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(new_filter(ni, nt, np, query.clone()));
                nw = t.elapsed().as_nanos();
            } else {
                let t = Instant::now();
                std::hint::black_box(new_filter(ni, nt, np, query.clone()));
                nw = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(old_filter(oi, ot, op, query.clone()));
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
        println!("n={n} old_median={om}ns new_median={nm}ns delta={pct:.2}% old_p95={} new_p95={} wins={wins}/30 checksum={}", p95(&old_s), p95(&new_s), oc.len());
    }
}
