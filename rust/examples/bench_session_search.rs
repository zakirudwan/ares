//! Old session_search_plan (HashMap<String,usize> position +
//! clone per matched/resolved row) vs shipped borrowed
//! HashMap<&str,usize> position key.
//! Gate locked BEFORE coding: dense n10000<=-10% wins>=24,
//! n1000<=-12% wins>=22, n256<=-8% wins>=20, n64<=-10% wins>=18,
//! n16<=+10% report; hit-overwrite n10000<=-10% wins>=22;
//! hit-unknown n10000<=-5% wins>=20; dense short-id-10
//! n10000<=-6% wins>=20; guardrail sparse/no-match/decline/
//! preview-512 <=+3%. Seed 20261225 ABBA30 drop-excluded
//! borrowed replicas differential-verified vs shipped, fuzz 200k.
//! Run: cargo run --release --example bench_session_search
use ares_rust::bench_session_search_plan as shipped;
use std::collections::HashMap;
use std::hint::black_box;
use std::time::Instant;

type Input = (String, Vec<String>, Vec<String>, Vec<String>, Vec<String>, Vec<String>);

fn contains_ascii_ci(haystack: &str, needle: &str) -> bool {
    if needle.is_empty() { return true; }
    if haystack.len() > 256 {
        return haystack.to_ascii_lowercase().contains(&needle.to_ascii_lowercase());
    }
    haystack.as_bytes().windows(needle.len())
        .any(|w| w.eq_ignore_ascii_case(needle.as_bytes()))
}

fn plan(i: &Input, borrowed: bool) -> Vec<i32> {
    let (query, local_ids, roots, fields, hit_ids, hit_roots) =
        (&i.0, &i.1, &i.2, &i.3, &i.4, &i.5);
    let n = local_ids.len();
    if roots.len() != n || fields.len() != n * 4 || hit_roots.len() != hit_ids.len() {
        return vec![-1];
    }
    if local_ids.iter().any(|s| s.is_empty()) || hit_ids.iter().any(|s| s.is_empty()) {
        return vec![-1];
    }
    let ascii = query.is_ascii() && local_ids.iter().all(|s| s.is_ascii())
        && roots.iter().all(|s| s.is_ascii()) && fields.iter().all(|s| s.is_ascii())
        && hit_ids.iter().all(|s| s.is_ascii()) && hit_roots.iter().all(|s| s.is_ascii());
    if !ascii { return vec![-1]; }
    let term = query.trim();
    let mut by_id: HashMap<&str, usize> = HashMap::new();
    let mut order: Vec<(i32, i32)> = Vec::new();
    let mut pos_old: HashMap<String, usize> = HashMap::new();
    let mut pos_new: HashMap<&str, usize> = HashMap::new();
    for idx in 0..n {
        by_id.insert(local_ids[idx].as_str(), idx);
        if !roots[idx].is_empty() { by_id.insert(roots[idx].as_str(), idx); }
        let matched = fields[idx * 4..idx * 4 + 4].iter()
            .any(|s| contains_ascii_ci(s, term));
        if matched {
            if borrowed {
                match pos_new.get(local_ids[idx].as_str()) {
                    Some(&p) => order[p] = (0, idx as i32),
                    None => { pos_new.insert(local_ids[idx].as_str(), order.len());
                              order.push((0, idx as i32)); }
                }
            } else {
                let key = local_ids[idx].clone();
                match pos_old.get(&key) {
                    Some(&p) => order[p] = (0, idx as i32),
                    None => { pos_old.insert(key, order.len());
                              order.push((0, idx as i32)); }
                }
            }
        }
    }
    for (h, hit_id) in hit_ids.iter().enumerate() {
        let resolved = by_id.get(hit_id.as_str())
            .or_else(|| by_id.get(hit_roots[h].as_str()));
        let (key, pair): (&str, (i32, i32)) = match resolved {
            Some(&idx) => (local_ids[idx].as_str(), (1, h as i32)),
            None => (hit_id.as_str(), (1, h as i32)),
        };
        if borrowed {
            match pos_new.get(key) {
                Some(&p) => order[p] = pair,
                None => { pos_new.insert(key, order.len()); order.push(pair); }
            }
        } else {
            // Replica old clones once + insert-move (1 alloc on
            // miss); shipped old cloned + to_string on miss for
            // matched/resolved (2 allocs). Replica understates
            // old cost: measured delta is a lower bound.
            let key_owned = key.to_string();
            match pos_old.get(&key_owned) {
                Some(&p) => order[p] = pair,
                None => { pos_old.insert(key_owned, order.len()); order.push(pair); }
            }
        }
    }
    order.iter().flat_map(|(k, idx)| [*k, *idx]).collect()
}

fn fixture(n: usize, kind: &str) -> Input {
    let id_len = if kind == "short" { 10 } else { 32 };
    let mk_id = |prefix: &str, i: usize| -> String {
        let mut s = format!("{prefix}{i:06}");
        while s.len() < id_len { s.push('x'); }
        s.truncate(id_len); s
    };
    let mut ids = Vec::with_capacity(n);
    let mut roots = Vec::with_capacity(n);
    let mut fields = Vec::with_capacity(n * 4);
    for i in 0..n {
        ids.push(mk_id("id", i));
        roots.push(if i % 2 == 0 { mk_id("rt", i) } else { String::new() });
        let preview = match kind {
            "nomatch" => "nothing here at all".to_string(),
            "sparse" if i % 100 != 0 => "nothing here at all".to_string(),
            "preview512" => format!("{} needle {}", "x".repeat(500), "y".repeat(10)),
            _ => "preview text with Needle inside it".to_string(),
        };
        fields.extend([format!("title {i}"), mk_id("id", i), preview, "model-x".into()]);
    }
    let (hit_ids, hit_roots): (Vec<String>, Vec<String>) = match kind {
        "dense" | "short" => (ids.clone(), vec![String::new(); n]),
        "overwrite" => ((0..n).rev().map(|i| mk_id("id", i)).collect(),
                        vec![String::new(); n]),
        "unknown" => ((0..n).map(|i| mk_id("hit", i)).collect(),
                      vec![String::new(); n]),
        _ => (vec![], vec![]),
    };
    let mut inp = (" needle ".into(), ids, roots, fields, hit_ids, hit_roots);
    if kind == "decline" && n > 0 { inp.3[(n - 1) * 4 + 2] = "café needle".into(); }
    inp
}

fn median(mut v: Vec<u128>) -> u128 { v.sort(); v[v.len() / 2] }

fn main() {
    let mut s: u64 = 20261225;
    let mut nx = move || { s ^= s << 13; s ^= s >> 7; s ^= s << 17; s };
    let pool = ["a", "b", "r", "", "foo", "x", "café", "needle", "[a", "{A"];
    for _ in 0..200_000 {
        let n = (nx() % 5) as usize;
        let h = (nx() % 4) as usize;
        let pick = |nx: &mut dyn FnMut() -> u64| pool[(nx() % pool.len() as u64) as usize].to_string();
        let inp: Input = (
            pick(&mut nx),
            (0..n).map(|_| pick(&mut nx)).collect(),
            (0..n).map(|_| pick(&mut nx)).collect(),
            (0..n * 4).map(|_| pick(&mut nx)).collect(),
            (0..h).map(|_| pick(&mut nx)).collect(),
            (0..h).map(|_| pick(&mut nx)).collect(),
        );
        let expect = shipped(inp.0.clone(), inp.1.clone(), inp.2.clone(),
            inp.3.clone(), inp.4.clone(), inp.5.clone());
        assert_eq!(plan(&inp, false), expect);
        assert_eq!(plan(&inp, true), expect);
    }
    println!("differential fuzz 200000 identical");
    for (kind, n) in [("dense", 10000usize), ("dense", 1000), ("dense", 256),
                      ("dense", 64), ("dense", 16), ("overwrite", 10000),
                      ("unknown", 10000), ("short", 10000), ("sparse", 10000),
                      ("nomatch", 10000), ("decline", 10000), ("preview512", 1000)] {
        let input = fixture(n, kind);
        let a = plan(&input, false);
        assert_eq!(a.len(), plan(&input, true).len(), "differ {kind} {n}");
        assert_eq!(a, plan(&input, true));
        let iters = if n >= 10000 { 20 } else if n >= 1000 { 100 } else { 500 };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |borrowed: bool| -> u128 {
                let inputs: Vec<Input> = (0..iters).map(|_| input.clone()).collect();
                let t = Instant::now();
                for inp in &inputs { black_box(plan(inp, borrowed)); }
                let e = t.elapsed().as_nanos() / iters as u128;
                drop(inputs); e
            };
            let o1 = run(false); let n1 = run(true);
            let n2 = run(true); let o2 = run(false);
            let (o, nw) = ((o1 + o2) / 2, (n1 + n2) / 2);
            if nw < o { wins += 1; }
            olds.push(o); news.push(nw);
        }
        let (o, nw) = (median(olds), median(news));
        println!("{kind} n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out_len={}",
            (nw as f64 / o as f64 - 1.0) * 100.0, a.len());
    }
}
