#[test]
fn accepts_text_and_rejects_a_different_value_type() {
    assert_eq!(validate(&Value::Text("example".into())), None);
    assert!(validate(&Value::Flag(true)).is_some());
}
