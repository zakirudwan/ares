use ares_rust::bench_cdi_live_tool_keep_plan as live_tool_keep_plan;
use std::time::Instant;

fn old_live_tool_keep_plan(identity_match: Vec<bool>, tool_id_match: Vec<bool>) -> Vec<bool> {
    if identity_match.len() != tool_id_match.len() {
        return Vec::new();
    }
    identity_match
        .iter()
        .zip(tool_id_match.iter())
        .map(|(a, b)| !(*a || *b))
        .collect()
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    for n in [0usize, 1, 256, 1000, 10000] {
        let identity: Vec<bool> = (0..n).map(|i| i % 97 == 0).collect();
        let tool_id: Vec<bool> = (0..n).map(|i| i % 101 == 0).collect();
        std::hint::black_box(live_tool_keep_plan(identity.clone(), tool_id.clone()));
        std::hint::black_box(old_live_tool_keep_plan(identity.clone(), tool_id.clone()));
        let old_samples: Vec<u128> = (0..30)
            .map(|_| {
                let t = Instant::now();
                std::hint::black_box(old_live_tool_keep_plan(
                    identity.clone(),
                    tool_id.clone(),
                ));
                t.elapsed().as_nanos()
            })
            .collect();
        let new_samples: Vec<u128> = (0..30)
            .map(|_| {
                let t = Instant::now();
                std::hint::black_box(live_tool_keep_plan(
                    identity.clone(),
                    tool_id.clone(),
                ));
                t.elapsed().as_nanos()
            })
            .collect();
        println!(
            "n={n} old_median_ns={} new_median_ns={}",
            median(old_samples),
            median(new_samples)
        );
    }
}
