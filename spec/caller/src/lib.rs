pub fn classify(count: i64) -> &'static str {
    match count {
        0..=3 => "low",
        4..=8 => "moderate",
        _ => "high (GEA style)",
    }
}
