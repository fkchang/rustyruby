use super::super::{Value, Values};

#[test]
fn shows_the_saved_name() {
    let saved = Values([("name", Value::Text("Ada".into()))].into());
    assert_eq!(super::details(&saved), vec![("Name", "Ada".into())]);
}
