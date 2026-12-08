//! Bench harness for the media-tags and Mermaid ports.
//! `cargo run --release --example bench_media_mermaid`
use std::time::Instant;

fn main() {
    let text = "Hasilnya siap.\nMEDIA:/home/jon/out/chart final.png\n".repeat(2000);
    let _ = ares_rust::bench_extract_media(text.clone());
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..20 {
        len = ares_rust::bench_extract_media(text.clone()).len();
    }
    println!("rust media 2000 tags x20 ms={} json={}", start.elapsed().as_millis(), len);

    let mut diagram = String::from("flowchart TD\n");
    for i in 0..200 {
        diagram.push_str(&format!("N{i}[Node {i}] -->|step| N{}[Next]\n", i + 1));
    }
    let _ = ares_rust::bench_parse_mermaid(diagram.clone());
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..200 {
        len = ares_rust::bench_parse_mermaid(diagram.clone()).len();
    }
    println!("rust mermaid 200 edges x200 ms={} json={}", start.elapsed().as_millis(), len);
}
