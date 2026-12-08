use ares_rust::{
    bench_canonical_adapt_shape, bench_canonical_confirmation_key,
    bench_gateway_bounded_event_outcome,
};
use std::time::Instant;

fn main() {
    let payload = r#"{"model":"gpt-x","provider":"openai","confirm":"tok","temperature":1.0,"options":{"b":2,"a":1}}"#;
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..100_000 {
        len += bench_canonical_confirmation_key("owner".into(), payload.into())
            .map(|k| k.len())
            .unwrap_or(0);
    }
    println!("confirmation key 100k: {:?} (out {len})", start.elapsed());

    let value = r#"{"branched_session_id":"s2","copied_messages":4,"revision":9}"#;
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..100_000 {
        len += bench_canonical_adapt_shape(value.into())
            .map(|k| k.len())
            .unwrap_or(0);
    }
    println!("adapt shape branch 100k: {:?} (out {len})", start.elapsed());

    let start = Instant::now();
    let mut acc = 0;
    for _ in 0..1_000_000 {
        acc += bench_gateway_bounded_event_outcome();
    }
    println!("bounded outcome 1M: {:?} (acc {acc})", start.elapsed());
}
