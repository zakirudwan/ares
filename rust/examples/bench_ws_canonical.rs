//! Old shape inline (2 encode_utf16 Vec collects per sort comparison),
//! new shipped ws_canonical_json. ABBA30, clone outside timing,
//! seed 20261225 fixture. Run: cargo run --release --example bench_ws_canonical
use ares_rust::bench_ws_canonical_json as new_canon;
use serde_json::{Map, Value};
use std::time::Instant;

fn old_canonical(value: &Value) -> Option<Value> {
    match value {
        Value::Object(map) => {
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort_by(|a, b| {
                a.encode_utf16()
                    .collect::<Vec<u16>>()
                    .cmp(&b.encode_utf16().collect::<Vec<u16>>())
            });
            let mut out = Map::new();
            for key in keys {
                out.insert(key.clone(), old_canonical(&map[key])?);
            }
            Some(Value::Object(out))
        }
        Value::Array(items) => Some(Value::Array(
            items.iter().map(old_canonical).collect::<Option<Vec<_>>>()?,
        )),
        Value::Number(n) => {
            let safe = n.is_i64()
                || n.is_u64()
                || n.as_f64()
                    .is_some_and(|f| f.is_finite() && f.fract() == 0.0 && f.abs() < 1e15);
            if safe {
                Some(value.clone())
            } else {
                None
            }
        }
        _ => Some(value.clone()),
    }
}
fn old_canon(value_json: String) -> Option<String> {
    let value: Value = serde_json::from_str(&value_json).ok()?;
    serde_json::to_string(&old_canonical(&value)?).ok()
}
fn fixture(n: usize) -> String {
    let mut s: u64 = 20261225;
    let mut rnd = move || {
        s ^= s << 13;
        s ^= s >> 7;
        s ^= s << 17;
        s
    };
    let mut keys: Vec<String> = (0..n)
        .map(|i| {
            let len = 8 + (rnd() % 17) as usize;
            let mut k: String = (0..len)
                .map(|_| (b'a' + (rnd() % 26) as u8) as char)
                .collect();
            if i % 97 == 0 {
                k.push('\u{10000}');
            }
            k
        })
        .collect();
    keys.sort();
    keys.dedup();
    let body: Vec<String> = keys.iter().map(|k| format!("\"{k}\":1")).collect();
    format!("{{{}}}", body.join(","))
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
    println!("bench ws_canonical_json rounds=30 ABBA clone-outside-timing seed=20261225");
    for n in [0usize, 1, 256, 1000, 10000] {
        let input = fixture(n);
        let oc = old_canon(input.clone());
        let nc = new_canon(input.clone());
        assert_eq!(oc, nc, "output mismatch n={n}");
        let checksum = oc.as_ref().map(|s| s.len()).unwrap_or(0);
        let mut old_s = Vec::new();
        let mut new_s = Vec::new();
        let mut wins = 0;
        for round in 0..30 {
            let (oi, ni) = (input.clone(), input.clone());
            let (mut o, mut nw) = (0u128, 0u128);
            if round % 2 == 0 {
                let t = Instant::now();
                std::hint::black_box(old_canon(oi));
                o = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(new_canon(ni));
                nw = t.elapsed().as_nanos();
            } else {
                let t = Instant::now();
                std::hint::black_box(new_canon(ni));
                nw = t.elapsed().as_nanos();
                let t = Instant::now();
                std::hint::black_box(old_canon(oi));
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
