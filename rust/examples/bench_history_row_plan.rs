use ares_rust::{
    bench_cc_history_row_hidden as cc_history_row_hidden,
    bench_cc_history_row_plan as cc_history_row_plan,
};
use std::time::Instant;

fn fixture(n: usize) -> (Vec<i64>, Vec<i64>) {
    let mut roles = Vec::with_capacity(n);
    let mut flags = Vec::with_capacity(n);
    for i in 0..n {
        match i % 6 {
            0 => {
                roles.push(0);
                flags.push(2048);
            }
            1 => {
                roles.push(1);
                flags.push(256 | 512 | 1024);
            }
            2 => {
                roles.push(3);
                flags.push(4096);
            }
            3 => {
                roles.push(0);
                flags.push(1);
            }
            4 => {
                roles.push(0);
                flags.push(8);
            }
            _ => {
                roles.push(1);
                flags.push(512);
            }
        }
    }
    (roles, flags)
}

fn median(mut v: Vec<u128>) -> u128 {
    v.sort();
    v[v.len() / 2]
}

fn main() {
    for n in [60usize, 500, 5000] {
        let (roles, flags) = fixture(n);
        // warmup
        std::hint::black_box(cc_history_row_plan(roles.clone(), flags.clone()));
        let batch = median(
            (0..30)
                .map(|_| {
                    let t = Instant::now();
                    std::hint::black_box(cc_history_row_plan(roles.clone(), flags.clone()));
                    t.elapsed().as_nanos()
                })
                .collect(),
        );
        let per_row = median(
            (0..30)
                .map(|_| {
                    let t = Instant::now();
                    let mut acc = 0i64;
                    for f in &flags {
                        if cc_history_row_hidden(f & 1 != 0, f & 2 != 0, f & 4 != 0) {
                            acc += 1;
                        }
                    }
                    std::hint::black_box(acc);
                    t.elapsed().as_nanos()
                })
                .collect(),
        );
        println!(
            "n={n} batch_plan_ns={batch} per_row_hidden_loop_ns={per_row} batch_ns_per_row={:.1}",
            batch as f64 / n as f64
        );
    }
}
