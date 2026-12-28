//! integrate57: session_search_plan skip by_id saat hit kosong.
//! Exact reserve dicoba, gate dense -25% FAIL (-22.89%/-20.11%
//! dua run), fallback terdeklarasi: ship skip-only.
//! Gate dikunci SEBELUM coding: primer nohit n10000<=-35%
//! wins>=26, n1000<=-20%>=24, n256<=-18%>=23, n64<=-15%>=22,
//! n16<=-12%>=21; sekunder sparse/nohit nomatch-nohit
//! n10000<=-40%, short-nohit<=-30%, preview512-nohit
//! n1000<=-8%; hit dense n10000<=-25%>=25, n1000<=-5%>=20,
//! n256<=-10%>=21, n64<=-5%, n16<=-3%, unknown n10000<=-12%,
//! sparse<=-8%; guardrail dup+decline <=+3%. Seed 20261225
//! ABBA30 drop-excluded, replica 4 mode old/skip/reserve/both
//! differential-verified vs shipped, fuzz 200k (hit kosong
//! dipaksa 50%) + 20k terstruktur.
//! Run: cargo run --release --example bench_session_search
use ares_rust::bench_session_search_plan as shipped;
use std::collections::HashMap;
use std::hint::black_box;
use std::time::Instant;

type Input = (String, Vec<String>, Vec<String>, Vec<String>, Vec<String>, Vec<String>);
// mode: 0 old, 1 skip-only, 2 reserve-only, 3 shipped (skip-only)
fn contains_ascii_ci(h: &str, needle: &str) -> bool {
    if needle.is_empty() { return true; }
    if h.len() > 256 {
        return h.to_ascii_lowercase().contains(&needle.to_ascii_lowercase());
    }
    h.as_bytes().windows(needle.len()).any(|w| w.eq_ignore_ascii_case(needle.as_bytes()))
}
fn plan(i: &Input, mode: u8) -> Vec<i32> {
    let (query, ids, roots, fields, hit_ids, hit_roots) =
        (&i.0, &i.1, &i.2, &i.3, &i.4, &i.5);
    let n = ids.len();
    if roots.len() != n || fields.len() != n * 4 || hit_roots.len() != hit_ids.len() {
        return vec![-1];
    }
    if ids.iter().any(|s| s.is_empty()) || hit_ids.iter().any(|s| s.is_empty()) {
        return vec![-1];
    }
    let ascii = query.is_ascii() && ids.iter().all(|s| s.is_ascii())
        && roots.iter().all(|s| s.is_ascii()) && fields.iter().all(|s| s.is_ascii())
        && hit_ids.iter().all(|s| s.is_ascii()) && hit_roots.iter().all(|s| s.is_ascii());
    if !ascii { return vec![-1]; }
    let term = query.trim();
    let build = mode == 0 || mode == 2 || !hit_ids.is_empty(); // mode3=skip-only shipped
    let mut by_id: HashMap<&str, usize> = if build && mode == 2 {
        HashMap::with_capacity(n + roots.iter().filter(|s| !s.is_empty()).count())
    } else { HashMap::new() };
    let mut order: Vec<(i32, i32)> = Vec::new();
    let mut position: HashMap<&str, usize> = HashMap::new();
    fn upsert<'a>(position: &mut HashMap<&'a str, usize>, order: &mut Vec<(i32, i32)>,
                  key: &'a str, pair: (i32, i32)) {
        match position.get(key) {
            Some(&p) => order[p] = pair,
            None => { position.insert(key, order.len()); order.push(pair); }
        }
    }
    for idx in 0..n {
        if build {
            by_id.insert(ids[idx].as_str(), idx);
            if !roots[idx].is_empty() { by_id.insert(roots[idx].as_str(), idx); }
        }
        if fields[idx * 4..idx * 4 + 4].iter().any(|s| contains_ascii_ci(s, term)) {
            upsert(&mut position, &mut order, ids[idx].as_str(), (0, idx as i32));
        }
    }
    for (h, hit_id) in hit_ids.iter().enumerate() {
        let resolved = by_id.get(hit_id.as_str())
            .or_else(|| by_id.get(hit_roots[h].as_str()));
        match resolved {
            Some(&idx) => upsert(&mut position, &mut order, ids[idx].as_str(), (1, h as i32)),
            None => upsert(&mut position, &mut order, hit_id, (1, h as i32)),
        }
    }
    order.iter().flat_map(|(k, idx)| [*k, *idx]).collect()
}
fn fixture(n: usize, kind: &str) -> Input {
    let id_len = if kind.contains("short") { 10 } else { 32 };
    let mk = |prefix: &str, i: usize| -> String {
        let mut s = format!("{prefix}{i:06}");
        while s.len() < id_len { s.push('x'); }
        s.truncate(id_len); s
    };
    let (mut ids, mut roots, mut fields) = (vec![], vec![], vec![]);
    for i in 0..n {
        let id = if kind == "dup" { mk("id", i % 2) } else { mk("id", i) };
        ids.push(id.clone());
        roots.push(if i % 2 == 0 { mk("rt", i) } else { String::new() });
        let preview = match kind {
            k if k.contains("nomatch") => "nothing here at all".to_string(),
            k if k.contains("sparse") && i % 100 != 0 => "nothing here at all".to_string(),
            k if k.contains("preview512") =>
                format!("{} needle {}", "x".repeat(500), "y".repeat(10)),
            _ => "preview text with Needle inside it".to_string(),
        };
        fields.extend([format!("title {i}"), id, preview, "model-x".into()]);
    }
    let (hit_ids, hit_roots): (Vec<String>, Vec<String>) = match kind {
        "dense" | "sparse" | "dup" => (ids.clone(), vec![String::new(); n]),
        "unknown" => ((0..n).map(|i| mk("hit", i)).collect(), vec![String::new(); n]),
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
    for t in 0..220_000 {
        let n = (nx() % 5) as usize;
        // hit kosong dipaksa 50% (t genap); 20k terakhir terstruktur dup/root
        let h = if t % 2 == 0 { 0 } else { (nx() % 4) as usize };
        let structured = t >= 200_000;
        let pick = |nx: &mut dyn FnMut() -> u64| pool[(nx() % 10) as usize].to_string();
        let inp: Input = if structured {
            ("needle".into(), vec!["a".into(); n], vec!["r".into(); n],
             (0..n * 4).map(|_| "needle".into()).collect(),
             vec!["r".into(); h], vec!["a".into(); h])
        } else {
            (pick(&mut nx), (0..n).map(|_| pick(&mut nx)).collect(),
             (0..n).map(|_| pick(&mut nx)).collect(),
             (0..n * 4).map(|_| pick(&mut nx)).collect(),
             (0..h).map(|_| pick(&mut nx)).collect(),
             (0..h).map(|_| pick(&mut nx)).collect())
        };
        let expect = shipped(inp.0.clone(), inp.1.clone(), inp.2.clone(),
            inp.3.clone(), inp.4.clone(), inp.5.clone());
        for mode in 0..4 { assert_eq!(plan(&inp, mode), expect, "mode {mode}"); }
    }
    println!("differential fuzz 220000 identical (200k + 20k structured)");
    for (kind, n) in [("nohit", 10000usize), ("nohit", 1000), ("nohit", 256),
                      ("nohit", 64), ("nohit", 16), ("sparse-nohit", 10000),
                      ("nomatch-nohit", 10000), ("short-nohit", 10000),
                      ("preview512-nohit", 1000), ("dense", 10000), ("dense", 1000),
                      ("dense", 256), ("dense", 64), ("dense", 16),
                      ("unknown", 10000), ("sparse", 10000), ("dup", 10000),
                      ("decline", 10000)] {
        let input = fixture(n, kind);
        let expect = plan(&input, 3);
        for mode in 0..4 { assert_eq!(plan(&input, mode), expect); }
        let iters = if n >= 10000 { 20 } else if n >= 1000 { 100 } else { 500 };
        let (mut olds, mut news, mut wins) = (vec![], vec![], 0);
        let (mut skips, mut reserves) = (vec![], vec![]);
        for _ in 0..30 {
            let run = |mode: u8| -> u128 {
                let inputs: Vec<Input> = (0..iters).map(|_| input.clone()).collect();
                let t = Instant::now();
                for inp in &inputs { black_box(plan(inp, mode)); }
                let e = t.elapsed().as_nanos() / iters as u128;
                drop(inputs); e
            };
            let o1 = run(0); let n1 = run(3); let n2 = run(3); let o2 = run(0);
            skips.push(run(1)); reserves.push(run(2));
            let (o, nw) = ((o1 + o2) / 2, (n1 + n2) / 2);
            if nw < o { wins += 1; }
            olds.push(o); news.push(nw);
        }
        let (o, nw) = (median(olds), median(news));
        let d = |v: u128| (v as f64 / o as f64 - 1.0) * 100.0;
        println!("{kind} n={n} old={o}ns shipped={nw}ns delta={:.2}% wins={wins}/30 abl_skip={:.2}% abl_reserve={:.2}% out_len={}",
            d(nw), d(median(skips)), d(median(reserves)), expect.len());
    }
}
