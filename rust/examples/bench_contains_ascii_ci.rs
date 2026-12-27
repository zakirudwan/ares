//! Old inline to_ascii_lowercase().contains() vs shipped
//! contains_ascii_ci plans. ABBA30, clone outside timing,
//! seed 20261225. Gate sparse q=zzq n=10000: companion <=-20%,
//! session <=-35%, wins>=24/30. Guardrail pre-registered:
//! preview 1024/4096 regression >+15% FAIL, adversarial
//! a*1024 needle aaaaaaaaab regression >+25% FAIL.
//! Run: cargo run --release --example bench_contains_ascii_ci
use ares_rust::{bench_project_session_filter_plan as new_sess, bench_session_search_plan as new_comp};
use std::collections::HashMap;
use std::time::Instant;

type Comp = (String, Vec<String>, Vec<String>, Vec<String>, Vec<String>, Vec<String>);
type Sess = (String, Vec<String>, Vec<String>, Vec<String>, Vec<String>, Vec<bool>);

fn old_comp(q: String, ids: Vec<String>, roots: Vec<String>, fields: Vec<String>, hits: Vec<String>, hroots: Vec<String>) -> Vec<i32> {
    let n = ids.len();
    if roots.len() != n || fields.len() != n * 4 || hroots.len() != hits.len() {
        return vec![-1];
    }
    if ids.iter().any(|s| s.is_empty()) || hits.iter().any(|s| s.is_empty()) {
        return vec![-1];
    }
    let ascii = q.is_ascii()
        && ids.iter().all(|s| s.is_ascii())
        && roots.iter().all(|s| s.is_ascii())
        && fields.iter().all(|s| s.is_ascii())
        && hits.iter().all(|s| s.is_ascii())
        && hroots.iter().all(|s| s.is_ascii());
    if !ascii {
        return vec![-1];
    }
    let term = q.trim().to_ascii_lowercase();
    let mut by_id: HashMap<&str, usize> = HashMap::new();
    let mut order: Vec<(i32, i32)> = Vec::new();
    let mut position: HashMap<String, usize> = HashMap::new();
    for i in 0..n {
        by_id.insert(ids[i].as_str(), i);
        if !roots[i].is_empty() {
            by_id.insert(roots[i].as_str(), i);
        }
        let matched = fields[i * 4..i * 4 + 4]
            .iter()
            .any(|s| s.to_ascii_lowercase().contains(&term));
        if matched {
            let key = ids[i].clone();
            match position.get(&key) {
                Some(&pos) => order[pos] = (0, i as i32),
                None => {
                    position.insert(key, order.len());
                    order.push((0, i as i32));
                }
            }
        }
    }
    for (h, hit_id) in hits.iter().enumerate() {
        let resolved = by_id.get(hit_id.as_str()).or_else(|| by_id.get(hroots[h].as_str()));
        let pair = match resolved {
            Some(&i) => (1, h as i32),
            None => (1, h as i32),
        };
        let key = match resolved {
            Some(&i) => ids[i].clone(),
            None => hit_id.clone(),
        };
        match position.get(&key) {
            Some(&pos) => order[pos] = pair,
            None => {
                position.insert(key, order.len());
                order.push(pair);
            }
        }
    }
    order.iter().flat_map(|(k, i)| [*k, *i]).collect()
}

fn old_sess(q: String, titles: Vec<String>, previews: Vec<String>, ids: Vec<String>, models: Vec<String>, shells: Vec<bool>) -> Vec<i32> {
    let fields = [&titles, &previews, &ids, &models];
    if !q.is_ascii() || fields.iter().any(|l| l.iter().any(|v| !v.is_ascii())) {
        return vec![-1];
    }
    let needle = q
        .trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}')
        .to_ascii_lowercase();
    let mut kept = Vec::new();
    for index in 0..titles.len() {
        if shells.get(index).copied().unwrap_or(false) {
            continue;
        }
        let matches = needle.is_empty()
            || fields.iter().any(|l| {
                l.get(index)
                    .is_some_and(|v| v.to_ascii_lowercase().contains(&needle))
            });
        if matches {
            kept.push(index as i32);
        }
    }
    kept
}

fn words(n: usize, field_len: usize) -> Vec<String> {
    let mut s: u64 = 20261225;
    let mut rnd = move || {
        s ^= s << 13;
        s ^= s >> 7;
        s ^= s << 17;
        s
    };
    (0..n)
        .map(|i| {
            let mut k: String = (0..field_len)
                .map(|_| {
                    let c = (b'a' + (rnd() % 26) as u8) as char;
                    if rnd() % 3 == 0 { c.to_ascii_uppercase() } else { c }
                })
                .collect();
            if i % 89 == 0 && field_len >= 4 {
                k.replace_range(field_len - 4.., "aZzq");
            }
            k
        })
        .collect()
}

fn comp_fixture(n: usize, q: &str, field_len: usize) -> Comp {
    (
        q.into(),
        (0..n).map(|i| format!("id{i}")).collect(),
        vec![String::new(); n],
        words(n * 4, field_len),
        vec![],
        vec![],
    )
}
fn sess_fixture(n: usize, q: &str, field_len: usize) -> Sess {
    (
        q.into(),
        words(n, field_len),
        words(n, field_len),
        (0..n).map(|i| format!("id{i}")).collect(),
        vec!["Model-X".into(); n],
        vec![false; n],
    )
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

fn bench<T: Clone>(label: &str, input: T, old: fn(T) -> Vec<i32>, new: fn(T) -> Vec<i32>) {
    let oc = old(input.clone());
    let nc = new(input.clone());
    assert_eq!(oc, nc, "output mismatch {label}");
    let (mut os, mut ns, mut wins) = (Vec::new(), Vec::new(), 0);
    for round in 0..30 {
        let (oi, ni) = (input.clone(), input.clone());
        let (mut o, mut nw) = (0u128, 0u128);
        if round % 2 == 0 {
            let t = Instant::now();
            std::hint::black_box(old(oi));
            o = t.elapsed().as_nanos();
            let t = Instant::now();
            std::hint::black_box(new(ni));
            nw = t.elapsed().as_nanos();
        } else {
            let t = Instant::now();
            std::hint::black_box(new(ni));
            nw = t.elapsed().as_nanos();
            let t = Instant::now();
            std::hint::black_box(old(oi));
            o = t.elapsed().as_nanos();
        }
        if nw < o {
            wins += 1;
        }
        os.push(o);
        ns.push(nw);
    }
    let (om, nm) = (median(&os), median(&ns));
    let pct = if om > 0 { (nm as f64 - om as f64) / om as f64 * 100.0 } else { 0.0 };
    println!("{label} old_median={om}ns new_median={nm}ns delta={pct:.2}% old_p95={} new_p95={} wins={wins}/30 out_len={}", p95(&os), p95(&ns), oc.len());
}

fn main() {
    for n in [0usize, 1, 256, 1000, 10000] {
        bench(&format!("companion sparse q=zzq n={n}"), comp_fixture(n, "zzq", 16),
            |(q, a, b, c, d, e)| old_comp(q, a, b, c, d, e),
            |(q, a, b, c, d, e)| new_comp(q, a, b, c, d, e));
        bench(&format!("session sparse q=zzq n={n}"), sess_fixture(n, "zzq", 16),
            |(q, a, b, c, d, e)| old_sess(q, a, b, c, d, e),
            |(q, a, b, c, d, e)| new_sess(q, a, b, c, d, e));
    }
    for len in [1024usize, 4096] {
        bench(&format!("session preview len={len} n=256 q=zzq"), sess_fixture(256, "zzq", len),
            |(q, a, b, c, d, e)| old_sess(q, a, b, c, d, e),
            |(q, a, b, c, d, e)| new_sess(q, a, b, c, d, e));
    }
    let adv = sess_fixture(256, "aaaaaaaaab", 0);
    let adv = (adv.0, vec!["a".repeat(1024); 256], adv.2, adv.3, adv.4, adv.5);
    bench("session adversarial a*1024 needle=aaaaaaaaab n=256", adv,
        |(q, a, b, c, d, e)| old_sess(q, a, b, c, d, e),
        |(q, a, b, c, d, e)| new_sess(q, a, b, c, d, e));
}
