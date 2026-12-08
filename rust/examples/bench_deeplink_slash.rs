use ares_rust::bench_parse_deeplink as parse_hermes_deep_link;
use ares_rust::bench_rank_slash as rank_local_slash_suggestions;
use std::time::Instant;

fn main() {
    let url = "hermes://open/chat/main?prefill=hello+world&archived=true&session=abc-123";
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..100_000 {
        len += parse_hermes_deep_link(Some(url.to_string())).len();
    }
    println!("deeplink 100k parse: {:?} (out {len})", start.elapsed());

    let rows: Vec<String> = (0..300)
        .map(|i| {
            format!(
                "{{\"name\":\"cmd{i}\",\"description\":\"d{i}\",\"skill\":false,\"resolvable\":true}}"
            )
        })
        .collect();
    let input = format!(
        "{{\"query\":\"cmd1\",\"limit\":60,\"rows\":[{}],\"aliases\":[]}}",
        rows.join(",")
    );
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..10_000 {
        len += rank_local_slash_suggestions(input.clone()).len();
    }
    println!("slash rank 300 rows x10k: {:?} (out {len})", start.elapsed());
}
