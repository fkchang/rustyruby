use gpui_kit::component::spinner::Spinner;

pub fn render(activity: &Activity, _: &mut Window, _: &mut App) -> AnyElement {
    if activity.running { Spinner::new().into_any_element() } else { div().into_any_element() }
}
