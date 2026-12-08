use ares_rust::{
    bench_decode_sse_frames as decode_sse_frames, bench_sanitize_speech as sanitize_text_for_speech,
};
use std::time::Instant;

fn main() {
    // 2,000 token frames, decoded as one batch per chunk of 50 frames.
    let frames: Vec<String> = (0..2000)
        .map(|i| {
            format!(
                "data: {{\"choices\":[{{\"delta\":{{\"content\":\"token{i} \"}},\"finish_reason\":null}}]}}"
            )
        })
        .collect();
    let start = Instant::now();
    let mut bytes = 0;
    for _ in 0..50 {
        for chunk in frames.chunks(50) {
            bytes += decode_sse_frames(chunk.to_vec()).len();
        }
    }
    println!(
        "sse_rust_ms={} bytes={}",
        start.elapsed().as_millis(),
        bytes
    );

    let paragraph = "## Ringkasan\n\nModel **baru** membaca [dokumentasi](https://example.com/docs) dan file `config.yaml` dalam 3,5 detik. Lihat MEDIA:/tmp/laporan.pdf untuk detailnya.\n\n| Model | Harga |\n| --- | ---: |\n| a | 1 |\n\n";
    let text = paragraph.repeat(120);
    println!("speech_chars={}", text.len());
    let start = Instant::now();
    let mut out = String::new();
    for _ in 0..50 {
        out = sanitize_text_for_speech(text.clone());
    }
    println!(
        "speech_rust_ms={} out_chars={}",
        start.elapsed().as_millis(),
        out.len()
    );
    println!("speech_out_prefix={}", &out[..out.len().min(160)]);
}
