//! Test-only allocator. Keep unsafe code outside the generated application.
//! Only use with isolated or serial test execution.
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

struct Meter;
static CALLS: AtomicUsize = AtomicUsize::new(0);

#[global_allocator]
static METER: Meter = Meter;

// SAFETY: Each operation forwards the original pointer, size and layout
// unchanged to System. The counter cannot allocate or panic.
unsafe impl GlobalAlloc for Meter {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.alloc(layout) }
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.alloc_zeroed(layout) }
    }

    unsafe fn realloc(&self, ptr: *mut u8, old: Layout, new: usize) -> *mut u8 {
        CALLS.fetch_add(1, Relaxed);
        unsafe { System.realloc(ptr, old, new) }
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

pub fn calls() -> usize {
    CALLS.load(Relaxed)
}

pub fn check(start: usize, limit: u64, site: &str) {
    let actual = (calls() - start) as u64;
    eprintln!("rustyrb allocations: {actual} (limit {limit}) at {site}");
    assert!(actual <= limit, "{site}: allocation budget exceeded: {actual} > {limit}");
}
