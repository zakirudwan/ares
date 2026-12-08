use ares_rust::bench_strip_tool_result_text;
use std::time::Instant;

fn main() {
    let text = format!(
        "{}\\n<untrusted_tool_result>{}</untrusted_tool_result>\\n{}",
        "answer words ".repeat(400),
        "raw tool output ".repeat(400),
        "done ".repeat(100)
    );
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..1_000 {
        len += bench_strip_tool_result_text(text.clone()).len();
    }
    println!("strip_tool_result_text 1k: {:?} len={len}", start.elapsed());
}
