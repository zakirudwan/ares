use std::future::Future;
use std::task::{Context, Poll};
use std::time::Instant;

fn block_on<F: Future>(future: F) -> F::Output {
    let mut future = Box::pin(future);
    let waker = std::task::Waker::noop();
    let mut context = Context::from_waker(waker);
    loop {
        if let Poll::Ready(output) = future.as_mut().poll(&mut context) {
            return output;
        }
    }
}

fn main() {
    // The production iteration count; never lowered for speed.
    let start = Instant::now();
    let key = block_on(ares_rust::bench_derive_backup_key(
        b"correct horse battery staple".to_vec(),
        vec![7u8; 16],
        210_000,
    ));
    println!(
        "derive_backup_key 210k iterations: {:?} key_len={}",
        start.elapsed(),
        key.len()
    );
}
