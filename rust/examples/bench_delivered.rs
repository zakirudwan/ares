use ares_rust::{bench_bound_index_lines, bench_protect_lazy_quote_links};

use std::time::Instant;

fn main() {
    let long = format!("# {}\n> {}\n[a](/tmp/r.pdf)\n", "word ".repeat(600), "quoted ".repeat(300));
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..1_000 {
        len += bench_bound_index_lines(long.clone()).map_or(0, |s| s.len());
    }
    println!("bound_index_lines 1k: {:?} len={len}", start.elapsed());

    let text = "> quoted words\n[report](/tmp/r.pdf)\n".repeat(100);
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..1_000 {
        len += bench_protect_lazy_quote_links(text.clone()).map_or(0, |s| s.len());
    }
    println!("protect_lazy_quote_links 1k: {:?} len={len}", start.elapsed());
}
