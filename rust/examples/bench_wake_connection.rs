//! Old wake_connection_index_plan (profile_key + to_ascii_lowercase
//! allocs per row, port to_string per row) vs shipped borrowed
//! profile + eq_ignore_ascii_case host + hoisted port.
//! Gate locked BEFORE coding (audit gate, stricter): match-last
//! primer n10000 <=-40%, n1000 <=-35%, n256 <=-25% wins>=24/22,
//! guardrail early-match/decline <=+5%. Seed 20261225 ABBA30,
//! drop-excluded borrowed replicas differential-verified vs shipped.
//! Run: cargo run --release --example bench_wake_connection
use ares_rust::bench_wake_connection_index_plan as new_plan;
use std::hint::black_box;
use std::time::Instant;

type Input = (Vec<String>, String, String, i32, bool, String, String, String, String);

fn profile_key(name: &str) -> String {
    let v = name.trim();
    if v.is_empty() { "default".to_string() } else { v.to_string() }
}

fn old_borrowed(i: &Input) -> i32 {
    let (rows, from_id, from_host, from_port, from_https, fdp, fdpre, fdgw, profile) =
        (&i.0, &i.1, &i.2, i.3, i.4, &i.5, &i.6, &i.7, &i.8);
    let scalars = [from_id, from_host, fdp, fdpre, fdgw, profile];
    if rows.len() % 9 != 0 || scalars.iter().any(|v| !v.is_ascii())
        || rows.iter().any(|v| !v.is_ascii()) { return -2; }
    let wanted = profile_key(profile);
    let from_host_l = from_host.trim().to_ascii_lowercase();
    for (index, row) in rows.chunks_exact(9).enumerate() {
        if &row[0] == from_id { continue; }
        if profile_key(&row[1]) != wanted { continue; }
        if row[2].trim().to_ascii_lowercase() != from_host_l { continue; }
        if row[3] != from_port.to_string()
            || row[4] != if from_https { "1" } else { "0" }
            || &row[5] != fdp || &row[6] != fdpre || &row[7] != fdgw { continue; }
        return index as i32;
    }
    -1
}

fn new_borrowed(i: &Input) -> i32 {
    let (rows, from_id, from_host, from_port, from_https, fdp, fdpre, fdgw, profile) =
        (&i.0, &i.1, &i.2, i.3, i.4, &i.5, &i.6, &i.7, &i.8);
    let scalars = [from_id, from_host, fdp, fdpre, fdgw, profile];
    if rows.len() % 9 != 0 || scalars.iter().any(|v| !v.is_ascii())
        || rows.iter().any(|v| !v.is_ascii()) { return -2; }
    let wt = profile.trim();
    let wanted = if wt.is_empty() { "default" } else { wt };
    let from_host_t = from_host.trim();
    let from_port_s = from_port.to_string();
    for (index, row) in rows.chunks_exact(9).enumerate() {
        if &row[0] == from_id { continue; }
        let rp = row[1].trim();
        let rp = if rp.is_empty() { "default" } else { rp };
        if rp != wanted { continue; }
        if !row[2].trim().eq_ignore_ascii_case(from_host_t) { continue; }
        if row[3] != from_port_s
            || row[4] != if from_https { "1" } else { "0" }
            || &row[5] != fdp || &row[6] != fdpre || &row[7] != fdgw { continue; }
        return index as i32;
    }
    -1
}

fn fixture(n: usize, kind: &str) -> Input {
    let mut rows: Vec<String> = Vec::with_capacity(n * 9);
    for i in 0..n {
        // Most rows profile-match (alloc path old), host differs;
        // match at last row for primer.
        let (id, prof, host) = if kind == "early" && i == 0 {
            (format!("id{i}"), "work".to_string(), "HOST".to_string())
        } else if i + 1 == n && kind == "primer" {
            (format!("id{i}"), " work ".to_string(), " Host ".to_string())
        } else {
            (format!("id{i}"), "work".to_string(), format!("host{:05}.example", i % 100000))
        };
        rows.extend([id, prof, host, "443".into(), "1".into(),
                     "".into(), "".into(), "".into(), "".into()]);
    }
    if kind == "decline" && n > 0 { rows[(n - 1) * 9 + 8] = "café".into(); }
    (rows, "self".into(), "host".into(), 443, true,
     "".into(), "".into(), "".into(), "work".into())
}

fn median(mut v: Vec<u128>) -> u128 { v.sort(); v[v.len() / 2] }

fn main() {
    let mut s: u64 = 20261225;
    let mut nx = move || { s ^= s << 13; s ^= s >> 7; s ^= s << 17; s };
    let pool = ["work", "Work", "", " host ", "HOST", "café", "443", "0443", "1", "x", "default"];
    for _ in 0..200_000 {
        let n = (nx() % 5) as usize;
        let rows: Vec<String> = (0..n * 9)
            .map(|_| pool[(nx() % pool.len() as u64) as usize].into()).collect();
        let inp: Input = (rows, pool[(nx() % 4) as usize].into(), "host".into(),
            443, nx() % 2 == 0, "".into(), "".into(), "".into(),
            pool[(nx() % 4) as usize].into());
        let shipped = new_plan(inp.0.clone(), inp.1.clone(), inp.2.clone(), inp.3,
            inp.4, inp.5.clone(), inp.6.clone(), inp.7.clone(), inp.8.clone());
        assert_eq!(old_borrowed(&inp), shipped);
        assert_eq!(new_borrowed(&inp), shipped);
    }
    println!("differential fuzz 200000 identical");
    for (kind, n) in [("primer", 10000usize), ("primer", 1000), ("primer", 256),
                      ("early", 1000), ("decline", 1000)] {
        let input = fixture(n, kind);
        let a = old_borrowed(&input);
        assert_eq!(a, new_borrowed(&input), "differ {kind} {n}");
        let iters = if n >= 10000 { 10 } else if n >= 1000 { 100 } else { 500 };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |new: bool| -> u128 {
                let inputs: Vec<Input> = (0..iters).map(|_| input.clone()).collect();
                let t = Instant::now();
                for inp in &inputs {
                    black_box(if new { new_borrowed(inp) } else { old_borrowed(inp) });
                }
                let e = t.elapsed().as_nanos() / iters as u128;
                drop(inputs);
                e
            };
            let o1 = run(false); let n1 = run(true);
            let n2 = run(true); let o2 = run(false);
            let (o, nw) = ((o1 + o2) / 2, (n1 + n2) / 2);
            if nw < o { wins += 1; }
            olds.push(o); news.push(nw);
        }
        let (o, nw) = (median(olds), median(news));
        println!("{kind} n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out={a}",
            (nw as f64 / o as f64 - 1.0) * 100.0);
    }
}
