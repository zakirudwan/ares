use ares_rust::bench_is_likely_echo;
use std::time::Instant;

fn main() {
    let spoken = "the quick brown fox jumps over the lazy dog and keeps running through the forest ".repeat(30);
    let start = Instant::now();
    let mut hits = 0;
    for _ in 0..1_000 {
        if bench_is_likely_echo("wait one moment please".into(), spoken.clone()) == Some(true) {
            hits += 1;
        }
    }
    println!("is_likely_echo 1k: {:?} hits={hits}", start.elapsed());
}
