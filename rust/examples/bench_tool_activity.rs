//! Old tool_activity_update_index (to_ascii_lowercase alloc n+1) vs
//! shipped eq_ignore_ascii_case zero-alloc + break count>=2.
//! ABBA30, seed 20261225. HARNESS RE-DECLARED before rebench
//! (parent, 28 Dec): drop-excluded — clone AND drop of input-owned
//! Strings outside timing, identical both sides, via borrowed
//! replicas of old/new algorithm (differential-verified vs shipped
//! owned entry). Gate unchanged, not loosened post-hoc.
//! Gate declared before coding: primer sole-anon-end n10000 <=-50%
//! wins>=24, n1000 <=-40% wins>=22, n256 <=-30% wins>=20;
//! guardrail <=+5% (known-early, start, non-ascii-end, 95% terminal
//! n1000), n16 <=+10%.
//! Run: cargo run --release --example bench_tool_activity
use ares_rust::bench_tool_activity_update_index as new_plan;
use std::hint::black_box;
use std::time::Instant;

type Input = (Vec<String>, Vec<bool>, Vec<String>, Vec<bool>, String, String, bool, String);

fn old_plan(
    tool_ids: Vec<String>, has_tool_id: Vec<bool>, names: Vec<String>,
    is_terminal: Vec<bool>, update_tool_id: String, update_name: String,
    update_is_running: bool, event_type: String,
) -> i32 {
    if update_tool_id.is_empty() { return -1; }
    for (i, id) in tool_ids.iter().enumerate() {
        if has_tool_id.get(i).copied().unwrap_or(false) && id == &update_tool_id {
            return i as i32;
        }
    }
    if event_type == "tool.start" || update_is_running { return -1; }
    if !update_name.is_ascii() || names.iter().any(|n| !n.is_ascii()) { return -2; }
    let update_lower = update_name.to_ascii_lowercase();
    let mut candidate: i32 = -1;
    let mut count = 0;
    for (i, name) in names.iter().enumerate() {
        if !is_terminal.get(i).copied().unwrap_or(false)
            && name.to_ascii_lowercase() == update_lower
        {
            candidate = i as i32;
            count += 1;
        }
    }
    if count == 1 && !has_tool_id.get(candidate as usize).copied().unwrap_or(false) {
        candidate
    } else { -1 }
}


fn old_borrowed(i: &Input) -> i32 {
    let (tool_ids, has_tool_id, names, is_terminal, update_tool_id, update_name, update_is_running, event_type) =
        (&i.0, &i.1, &i.2, &i.3, &i.4, &i.5, i.6, &i.7);
    if update_tool_id.is_empty() { return -1; }
    for (idx, id) in tool_ids.iter().enumerate() {
        if has_tool_id.get(idx).copied().unwrap_or(false) && id == update_tool_id { return idx as i32; }
    }
    if event_type == "tool.start" || update_is_running { return -1; }
    if !update_name.is_ascii() || names.iter().any(|n| !n.is_ascii()) { return -2; }
    let update_lower = update_name.to_ascii_lowercase();
    let (mut candidate, mut count) = (-1i32, 0);
    for (idx, name) in names.iter().enumerate() {
        if !is_terminal.get(idx).copied().unwrap_or(false) && name.to_ascii_lowercase() == update_lower {
            candidate = idx as i32; count += 1;
        }
    }
    if count == 1 && !has_tool_id.get(candidate as usize).copied().unwrap_or(false) { candidate } else { -1 }
}

fn new_borrowed(i: &Input) -> i32 {
    // Replica persis shipped gateway_activity logic.
    let (tool_ids, has_tool_id, names, is_terminal, update_tool_id, update_name, update_is_running, event_type) =
        (&i.0, &i.1, &i.2, &i.3, &i.4, &i.5, i.6, &i.7);
    if update_tool_id.is_empty() { return -1; }
    for (idx, id) in tool_ids.iter().enumerate() {
        if has_tool_id.get(idx).copied().unwrap_or(false) && id == update_tool_id { return idx as i32; }
    }
    if event_type == "tool.start" || update_is_running { return -1; }
    if !update_name.is_ascii() || names.iter().any(|n| !n.is_ascii()) { return -2; }
    let (mut candidate, mut count) = (-1i32, 0);
    for (idx, name) in names.iter().enumerate() {
        if !is_terminal.get(idx).copied().unwrap_or(false) && name.eq_ignore_ascii_case(update_name) {
            candidate = idx as i32; count += 1;
            if count >= 2 { break; }
        }
    }
    if count == 1 && !has_tool_id.get(candidate as usize).copied().unwrap_or(false) { candidate } else { -1 }
}

fn fixture(n: usize, kind: &str) -> Input {
    let mut state: u64 = 20261225;
    let mut next = move || { state ^= state << 13; state ^= state >> 7; state ^= state << 17; state };
    // Names 8-16 chars, >=half same length, shared prefix.
    let mut names: Vec<String> = (0..n).map(|i| {
        if i % 2 == 0 { format!("tool{:04}abcd", i % 10000) }
        else { format!("tool{:04}abcdefgh", i % 10000) }
    }).collect();
    for i in (1..n).rev() { let j = (next() % (i as u64 + 1)) as usize; names.swap(i, j); }
    let mut terminal = vec![false; n];
    let mut ids = vec![String::new(); n];
    let mut has = vec![false; n];
    let (mut uid, mut uname, mut running, mut event) =
        ("late".to_string(), String::new(), false, "tool.progress".to_string());
    match kind {
        "known" => { ids[0] = "known".into(); has[0] = true; uid = "known".into(); uname = names[n-1].to_uppercase(); }
        "start" => { event = "tool.start".into(); uname = names[n-1].to_uppercase(); }
        "nonascii" => { names[n-1] = "réad".into(); uname = "tool0001abcd".into(); }
        "terminal95" => {
            for t in terminal.iter_mut().take(n * 95 / 100) { *t = true; }
            uname = names[n-1].to_uppercase();
        }
        _ => { uname = names[n-1].to_uppercase(); }
    }
    let _ = &mut running;
    (ids, has, names, terminal, uid, uname, running, event)
}

fn median(mut v: Vec<u128>) -> u128 { v.sort(); v[v.len() / 2] }

fn main() {
    // Differential fuzz small.
    let mut s: u64 = 20261225;
    let mut nx = move || { s ^= s << 13; s ^= s >> 7; s ^= s << 17; s };
    let pool = ["read", "READ", "x", "réad", "", "A[", "a{", "tool"];
    for _ in 0..200_000 {
        let n = (nx() % 6) as usize;
        let names: Vec<String> = (0..n).map(|_| pool[(nx() % 8) as usize].into()).collect();
        let ids: Vec<String> = (0..n).map(|_| if nx() % 3 == 0 { "b".into() } else { String::new() }).collect();
        let has: Vec<bool> = (0..n).map(|_| nx() % 2 == 0).collect();
        let term: Vec<bool> = (0..n).map(|_| nx() % 2 == 0).collect();
        let uid = if nx() % 4 == 0 { "" } else if nx() % 4 == 1 { "b" } else { "late" };
        let uname = pool[(nx() % 8) as usize];
        let ev = if nx() % 5 == 0 { "tool.start" } else { "tool.progress" };
        let run = nx() % 5 == 0;
        let a = old_plan(ids.clone(), has.clone(), names.clone(), term.clone(), uid.into(), uname.into(), run, ev.into());
        let b = new_plan(ids.clone(), has.clone(), names.clone(), term.clone(), uid.into(), uname.into(), run, ev.into());
        assert_eq!(a, b);
        let inp: Input = (ids.clone(), has.clone(), names.clone(), term.clone(), uid.into(), uname.into(), run, ev.into());
        assert_eq!(old_borrowed(&inp), a);
        assert_eq!(new_borrowed(&inp), b);
    }
    println!("differential fuzz 200000 identical");
    for (kind, n) in [("primer",10000usize),("primer",1000),("primer",256),("primer",16),
                      ("known",1000),("start",1000),("nonascii",1000),("terminal95",1000)] {
        let input = fixture(n, kind);
        let a = old_plan(input.0.clone(),input.1.clone(),input.2.clone(),input.3.clone(),input.4.clone(),input.5.clone(),input.6,input.7.clone());
        let b = new_plan(input.0.clone(),input.1.clone(),input.2.clone(),input.3.clone(),input.4.clone(),input.5.clone(),input.6,input.7.clone());
        assert_eq!(a, b, "differ {kind} {n}");
        let iters = if n >= 10000 { 20 } else if n >= 1000 { 200 } else if n >= 256 { 1000 } else { 10000 };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |new: bool| -> u128 {
                let inputs: Vec<Input> = (0..iters).map(|_| input.clone()).collect();
                let t = Instant::now();
                for inp in &inputs {
                    black_box(if new { new_borrowed(inp) } else { old_borrowed(inp) });
                }
                let elapsed = t.elapsed().as_nanos() / iters as u128;
                drop(inputs); // drop-excluded: outside timing
                elapsed
            };
            let o1 = run(false); let n1 = run(true); let n2 = run(true); let o2 = run(false);
            let (o, nw) = ((o1+o2)/2, (n1+n2)/2);
            if nw < o { wins += 1; }
            olds.push(o); news.push(nw);
        }
        let (o, nw) = (median(olds), median(news));
        println!("{kind} n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out={a}",
            (nw as f64 / o as f64 - 1.0) * 100.0);
    }
}
