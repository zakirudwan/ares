use ares_rust::{bench_draft_git_commit_message, bench_is_safe_workspace_path};

use std::time::Instant;

fn main() {
    let paths = [
        "/home/user/project",
        "C:\\Users\\me\\project",
        "/home/../etc",
        "C:\\Users\\CON",
    ];
    let start = Instant::now();
    let mut ok = 0;
    for _ in 0..25_000 {
        for path in paths {
            if bench_is_safe_workspace_path(path.to_string()) {
                ok += 1;
            }
        }
    }
    println!("is_safe_workspace_path 100k: {:?} ok={ok}", start.elapsed());

    let mut diff = String::new();
    for i in 0..200 {
        diff.push_str(&format!("diff --git a/src/f{i}.dart b/src/f{i}.dart\n+line\n"));
    }
    let start = Instant::now();
    let mut len = 0;
    for _ in 0..1_000 {
        len += bench_draft_git_commit_message(diff.clone()).len();
    }
    println!(
        "draft_git_commit_message 1k (200 files): {:?} len={len}",
        start.elapsed()
    );
}
