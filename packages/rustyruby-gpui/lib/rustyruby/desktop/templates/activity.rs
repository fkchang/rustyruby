pub fn render(activity: &Activity, _: &mut Window, _: &mut App) -> AnyElement {
    div().child(activity.label.clone()).into_any_element()
}
