pub fn details(saved: &Values) -> RecordDetails {
    vec![("Name", saved.text("name").into())]
}
