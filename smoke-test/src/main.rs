//! Smoke-test program for the i586 (no SSE) toolchain bundle.
//!
//! It is not a unit test of the product: it only exercises the features the
//! real analyser relies on and that are the most likely to break on a
//! Pentium-class target. It must stay dependency-free (see Cargo.toml).
//!
//! Exit code: 0 when every check passes, 1 otherwise, so that
//! `scripts/smoke-test.sh` can run the binary natively where possible.

use std::collections::HashMap;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;

/// Floating point goes through the x87 FPU on this target (no SSE2): check
/// that results are sane, including transcendental functions that musl
/// implements in software or with x87 instructions.
fn check_float() -> bool {
    let hypot = (3.0_f64 * 3.0 + 4.0 * 4.0).sqrt();
    let angle = (std::f64::consts::PI / 6.0).sin();
    (hypot - 5.0).abs() < 1e-12 && (angle - 0.5).abs() < 1e-12
}

/// A 64-bit atomic compiles to `cmpxchg8b` on i586, the only 64-bit atomic
/// primitive of the Pentium: it must be available and correct under
/// contention (the analyser shares counters between threads).
fn check_atomics() -> bool {
    let counter = Arc::new(AtomicU64::new(0));
    let workers: Vec<_> = (0..4)
        .map(|_| {
            let counter = Arc::clone(&counter);
            thread::spawn(move || {
                for _ in 0..10_000 {
                    counter.fetch_add(1, Ordering::SeqCst);
                }
            })
        })
        .collect();
    for worker in workers {
        if worker.join().is_err() {
            return false;
        }
    }
    counter.load(Ordering::SeqCst) == 40_000
}

/// HashMap pulls in the std randomness path (getrandom on Linux): make sure
/// the statically linked musl build still reaches it.
fn check_collections() -> bool {
    let mut map = HashMap::new();
    for i in 0..1_000_u32 {
        map.insert(i, i.wrapping_mul(2_654_435_761));
    }
    map.get(&999) == Some(&999_u32.wrapping_mul(2_654_435_761))
}

fn main() {
    let ok = check_float() && check_atomics() && check_collections();
    println!("smoke-i586 {}", if ok { "ok" } else { "FAILED" });
    std::process::exit(if ok { 0 } else { 1 });
}
