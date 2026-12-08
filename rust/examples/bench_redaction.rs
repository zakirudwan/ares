//! Bench/parity harness for the transcript redaction port.
//! `cargo run --release --example bench_redaction`
use std::time::Instant;
// The api module is private to the crate; re-declare via include of the
// generated-free source is not possible, so this example uses the public
// FRB surface through a tiny shim in lib.rs (`bench_redact`).
fn main() {
    let big = format!("{}api_key=abcd1234efgh\n", "ordinary transcript line\n".repeat(80_000));
    let _ = ares_rust::bench_redact("api_key=abcd1234efgh".to_string());
    let start = Instant::now();
    let out = ares_rust::bench_redact(big);
    println!("rust 2MiB ms={} tail={}", start.elapsed().as_millis(), out[out.len()-22..].trim());
}
