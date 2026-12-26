//! Bench: chat-display live-tool keep plan (integrate30 REVISE).
//!
//! Clones are prepared OUTSIDE the timed region (the plan consumes its
//! inputs), rounds run ABBA (old,new / new,old alternating) to cancel
//! order bias, and each size prints median/p95 plus a checksum that
//! must match between the old inline shape and the shipped plan.
//!
//! Run: cargo run --release --example bench_cdi_live_tool_plan
use ares_rust::bench_cdi_live_tool_keep_plan as live_tool_keep_plan;
use std::time::Instant;

fn old_live_tool_keep_plan(identity_match: Vec<bool>, tool_id_match: Vec<bool>) -> Vec<bool> {
    if identity_match.len() != tool_id_match.len() {
        return Vec::new();
    }
    // Previous shipped shape (pre-integrate41): collect into a fresh Vec.
    identity_match
        .into_iter()
        .zip(tool_id_match)
        .map(|(a, b)| !(a || b))
        .collect()
}

fn checksum(keep: &[bool]) -> u64 {
    keep.iter()
        .enumerate()
        .filter(|(_, k)| **k)
        .map(|(i, _)| i as u64 + 1)
        .sum()
}

fn median(samples: &[u128]) -> u128 {
    let mut sorted = samples.to_vec();
    sorted.sort_unstable();
    sorted[sorted.len() / 2]
}

fn p95(samples: &[u128]) -> u128 {
    let mut sorted = samples.to_vec();
    sorted.sort_unstable();
    sorted[((sorted.len() * 95) / 100).saturating_sub(1)]
}

fn main() {
    println!("bench cdi live-tool keep plan rounds=30 ABBA clone-outside-timing");
    for n in [0usize, 1, 256, 1000, 10000] {
        let identity: Vec<bool> = (0..n).map(|i| i % 97 == 0).collect();
        let tool_id: Vec<bool> = (0..n).map(|i| i % 101 == 0).collect();
        // Warm-up + checksum identity gate.
        let old_checksum = checksum(&old_live_tool_keep_plan(identity.clone(), tool_id.clone()));
        let new_checksum = checksum(&live_tool_keep_plan(identity.clone(), tool_id.clone()));
        assert_eq!(old_checksum, new_checksum, "checksum mismatch n={n}");
        // Pre-clone every round's inputs outside the timed region.
        let old_inputs: Vec<(Vec<bool>, Vec<bool>)> = (0..30)
            .map(|_| (identity.clone(), tool_id.clone()))
            .collect();
        let new_inputs: Vec<(Vec<bool>, Vec<bool>)> = (0..30)
            .map(|_| (identity.clone(), tool_id.clone()))
            .collect();
        let mut old_samples = Vec::with_capacity(30);
        let mut new_samples = Vec::with_capacity(30);
        let mut new_wins = 0usize;
        for (round, (old_in, new_in)) in old_inputs.into_iter().zip(new_inputs).enumerate() {
            let time_old = |input: (Vec<bool>, Vec<bool>)| {
                let t = Instant::now();
                std::hint::black_box(old_live_tool_keep_plan(input.0, input.1));
                t.elapsed().as_nanos()
            };
            let time_new = |input: (Vec<bool>, Vec<bool>)| {
                let t = Instant::now();
                std::hint::black_box(live_tool_keep_plan(input.0, input.1));
                t.elapsed().as_nanos()
            };
            // ABBA: even rounds old->new, odd rounds new->old.
            let (old_ns, new_ns) = if round % 2 == 0 {
                let o = time_old(old_in);
                let nw = time_new(new_in);
                (o, nw)
            } else {
                let nw = time_new(new_in);
                let o = time_old(old_in);
                (o, nw)
            };
            if new_ns < old_ns {
                new_wins += 1;
            }
            old_samples.push(old_ns);
            new_samples.push(new_ns);
        }
        let old_median = median(&old_samples);
        let new_median = median(&new_samples);
        let delta = if old_median == 0 {
            0.0
        } else {
            (new_median as f64 - old_median as f64) / old_median as f64 * 100.0
        };
        println!(
            "n={n} old_median_ns={old_median} old_p95_ns={} new_median_ns={new_median} new_p95_ns={} median_delta_pct={delta:.2} new_wins={new_wins}/30 checksum={old_checksum}",
            p95(&old_samples),
            p95(&new_samples),
        );
    }
}
