use ares_rust::bench_home_digest_plan;
use std::time::Instant;

fn main() {
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..10_000 {
        len += bench_home_digest_plan(500).len();
    }
    println!("home_digest_plan 500x10k: {:?} len={len}", start.elapsed());
}
