use ares_rust::{bench_classify_legacy, bench_detect_embed};

use std::time::Instant;

fn main() {
    let urls = [
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "https://www.google.com.au/maps/place/Bondi+Beach/@-33.89,151.27,15z",
        "https://example.com/some/page",
        "https://x.com/someone/status/1790000000000000000",
    ];
    let start = Instant::now();
    let mut hits = 0;
    for _ in 0..25_000 {
        for url in urls {
            if bench_detect_embed(url.to_string()) != "null" {
                hits += 1;
            }
        }
    }
    println!("detect_embed 100k: {:?} hits={hits}", start.elapsed());

    let body = "[IMPORTANT: Background process proc_1 completed normally (exit code 0).\nCommand: ls -la /some/dir\nOutput:\n".to_string()
        + &"file.txt\n".repeat(200)
        + "]";
    let start = Instant::now();
    let mut mask = 0;
    for _ in 0..10_000 {
        mask |= bench_classify_legacy(body.clone());
    }
    println!("classify_legacy 10k ({} chars): {:?} mask={mask}", body.len(), start.elapsed());
}
