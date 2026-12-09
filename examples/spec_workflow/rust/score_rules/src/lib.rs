/// A hand-written Rust implementation, independently callable by a Rust program.
pub fn adjusted_score(score: i64) -> i64 {
    score.checked_add(3).and_then(|adjusted| adjusted.checked_mul(2))
        .expect("score outside i64 range")
}
