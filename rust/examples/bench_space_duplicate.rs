//! Old space_duplicate_code (to_ascii_lowercase alloc per name plus
//! target) vs shipped eq_ignore_ascii_case zero-alloc. ABBA30, clone
//! outside timing, seed 20261225.
//! Gate n=10000 <=-30% wins>=24/30, n=1000 <=-10%, n=256 <=+5%.
//! Run: cargo run --release --example bench_space_duplicate
use ares_rust::bench_space_duplicate_code as new_code;
use std::hint::black_box;
use std::time::Instant;

type Input = (Vec<String>, Vec<String>, String);

fn old_code(
    ids: Vec<String>,
    names: Vec<String>,
    normalized: String,
    has_exclude: bool,
    exclude_id: String,
) -> i32 {
    if ids.len() != names.len() {
        return -1;
    }
    if !normalized.is_ascii() || names.iter().any(|n| !n.is_ascii()) {
        return -1;
    }
    let target = normalized.to_ascii_lowercase();
    i32::from(ids.iter().zip(&names).any(|(id, name)| {
        (!has_exclude || *id != exclude_id) && name.to_ascii_lowercase() == target
    }))
}

fn fixture(n: usize) -> Input {
    let mut state: u64 = 20261225;
    let mut next = move || {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state
    };
    // Sparse: 16-char names, only the last row duplicates (case-flipped),
    // so the scan walks every row before matching.
    let ids: Vec<String> = (0..n).map(|i| format!("id{i:06}")).collect();
    let mut names: Vec<String> = (0..n)
        .map(|i| {
            let mut s = String::with_capacity(16);
            for k in 0..16 {
                s.push((b'a' + ((next() >> (k % 8 * 8)) % 26) as u8) as char);
            }
            let _ = i;
            s
        })
        .collect();
    let normalized = if n == 0 {
        "zzzzzzzzzzzzzzzz".to_string()
    } else {
        let last = names[n - 1].to_ascii_uppercase();
        names[n - 1] = last.clone();
        last.to_ascii_lowercase()
    };
    (ids, names, normalized)
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    // Guardrail: Kelvin decline + exclude case-sensitivity identical.
    for (ids, names, norm, ex, xid) in [
        (
            vec!["a".to_string()],
            vec!["kelvin".to_string()],
            "\u{212A}elvin".to_string(),
            false,
            String::new(),
        ),
        (
            vec!["A".to_string()],
            vec!["Work".to_string()],
            "work".to_string(),
            true,
            "a".to_string(),
        ),
    ] {
        assert_eq!(
            old_code(ids.clone(), names.clone(), norm.clone(), ex, xid.clone()),
            new_code(ids, names, norm, ex, xid)
        );
    }
    for n in [256usize, 1000, 10000] {
        let input = fixture(n);
        let a = old_code(
            input.0.clone(),
            input.1.clone(),
            input.2.clone(),
            false,
            String::new(),
        );
        let b = new_code(
            input.0.clone(),
            input.1.clone(),
            input.2.clone(),
            false,
            String::new(),
        );
        assert_eq!(a, b, "output differ n={n}");
        assert_eq!(a, 1, "sparse duplicate missed n={n}");
        let iters = if n >= 10000 {
            50
        } else if n >= 1000 {
            500
        } else {
            2000
        };
        let (mut olds, mut news, mut wins) = (Vec::new(), Vec::new(), 0);
        for _ in 0..30 {
            let run = |new: bool| -> u128 {
                let inputs: Vec<Input> = (0..iters).map(|_| input.clone()).collect();
                let t = Instant::now();
                for (ids, names, norm) in inputs {
                    black_box(if new {
                        new_code(ids, names, norm, false, String::new())
                    } else {
                        old_code(ids, names, norm, false, String::new())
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
            "n={n} old_median={o}ns new_median={nw}ns delta={:.2}% wins={wins}/30 out={a}",
            (nw as f64 / o as f64 - 1.0) * 100.0
        );
    }
}
