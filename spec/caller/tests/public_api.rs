use project_switching::classify;

#[test]
fn classifies_switching() {
    assert_eq!(classify(3), "low");
    assert_eq!(classify(4), "moderate");
    assert_eq!(classify(9), "high (GEA style)");
}
