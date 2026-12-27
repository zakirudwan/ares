//! Old lan_candidate_targets (Vec<String> linear dedup, lowercase key
//! allocation per candidate) vs shipped HashSet<CiKey> borrowed
//! eq_ignore_ascii_case. ABBA30, clone outside timing, seed 20261225.
//! Gate declared before coding: N4096 <=-50% wins>=24, N1016 <=-30%
//! wins>=20, N254 guardrail <=+5%, duplicate-heavy N4096 <=-50%,
//! extra-only N32 <=+10%.
//! Run: cargo run --release --example bench_lan_targets
use ares_rust::bench_lan_candidate_targets as new_plan;
use std::hint::black_box;
use std::time::Instant;

fn old_plan(
    extra_hosts: Vec<String>,
    extra_target_ports: Vec<i32>,
    port: i32,
    extra_ports: Vec<i32>,
    hosts: Vec<String>,
) -> Vec<String> {
    if extra_hosts.len() != extra_target_ports.len()
        || extra_hosts.iter().chain(hosts.iter()).any(|h| !h.is_ascii())
    {
        return vec!["-1".to_string()];
    }
    let mut seen: Vec<String> = Vec::new();
    let mut out: Vec<String> = Vec::new();
    let add = |host: &str, p: i32, seen: &mut Vec<String>, out: &mut Vec<String>| {
        let key = format!("{}|{}", host.to_ascii_lowercase(), p);
        if !seen.contains(&key) {
            seen.push(key);
            out.push(format!("{host}|{p}"));
        }
    };
    for (host, p) in extra_hosts.iter().zip(extra_target_ports.iter()) {
        add(host, *p, &mut seen, &mut out);
    }
    let mut ports: Vec<i32> = Vec::new();
    for p in std::iter::once(port).chain(extra_ports) {
        if !ports.contains(&p) {
            ports.push(p);
        }
    }
    for p in ports {
        for host in &hosts {
            add(host, p, &mut seen, &mut out);
        }
    }
    out
}

type Input = (Vec<String>, Vec<i32>, i32, Vec<i32>, Vec<String>);

fn fixture(n: usize, kind: &str) -> Input {
    let mut state: u64 = 20261225;
    let mut next = move || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    match kind {
        // Extra-only small: 32 extra targets, no sweep hosts.
        "extra" => {
            let hosts: Vec<String> = (0..n).map(|i| format!("Host-{i}.lan")).collect();
            let ports: Vec<i32> = (0..n).map(|i| 8000 + i as i32).collect();
            (hosts, ports, 8642, vec![], vec![])
        }
        // Duplicate-heavy: 64 unique hosts repeated to n, 4 ports.
        "dup" => {
            let hosts: Vec<String> = (0..n / 4)
                .map(|_| format!("HOST-{}.lan", (next() % 64) as usize))
                .collect();
            (vec![], vec![], 8642, vec![9119, 22, 443], hosts)
        }
        // Sweep: n unique hosts shuffled, 4 ports (port-major).
        _ => {
            let m = n / 4;
            let mut hosts: Vec<String> = (0..m).map(|i| format!("Host-{i}.lan")).collect();
            for i in (1..m).rev() {
                let j = (next() % (i as u64 + 1)) as usize;
                hosts.swap(i, j);
            }
            (vec![], vec![], 8642, vec![9119, 22, 443], hosts)
        }
    }
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    // Guardrail: decline + casing first-wins identical.
    for input in [
        (vec!["Ä".into()], vec![1], 1, vec![], vec![]),
        (vec!["HOST".into()], vec![9], 9, vec![], vec!["host".into()]),
        (vec!["a1".into(), "a".into()], vec![23, 123], 1, vec![], vec![]),
    ] {
        let (e, ep, p, xp, h) = input;
        assert_eq!(
            old_plan(e.clone(), ep.clone(), p, xp.clone(), h.clone()),
            new_plan(e, ep, p, xp, h)
        );
    }
    for (kind, n) in [
        ("sweep", 4096usize),
        ("sweep", 1016),
        ("sweep", 254),
        ("dup", 4096),
        ("extra", 32),
    ] {
        let (e, ep, p, xp, h) = fixture(n, kind);
        let a = old_plan(e.clone(), ep.clone(), p, xp.clone(), h.clone());
        let b = new_plan(e.clone(), ep.clone(), p, xp.clone(), h.clone());
        assert_eq!(a, b, "output differ kind={kind} n={n}");
        let iters = if n >= 4096 {
            10
        } else if n >= 1000 {
            50
        } else if n >= 254 {
            200
        } else {
            2000
        };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |new: bool| -> u128 {
                let inputs: Vec<Input> = (0..iters)
                    .map(|_| (e.clone(), ep.clone(), p, xp.clone(), h.clone()))
                    .collect();
                let t = Instant::now();
                for (e2, ep2, p2, xp2, h2) in inputs {
                    black_box(if new {
                        new_plan(e2, ep2, p2, xp2, h2)
                    } else {
                        old_plan(e2, ep2, p2, xp2, h2)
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
            "{kind} n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out_len={}",
            (nw as f64 / o as f64 - 1.0) * 100.0,
            a.len()
        );
    }
}
