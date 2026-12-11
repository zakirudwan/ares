//! Bench for the flag-only bounded outcome. The confirmation-key and
//! adapt-shape benches were removed with those crossings: key formatting
//! and receipt shaping are Dart-pure now.
use ares_rust::bench_gateway_bounded_event_outcome;
use std::time::Instant;

fn main() {
    let start = Instant::now();
    let mut acc = 0;
    for _ in 0..1_000_000 {
        acc += bench_gateway_bounded_event_outcome();
    }
    println!("bounded outcome 1M: {:?} (acc {acc})", start.elapsed());
}
