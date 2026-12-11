use gpui_kit::component::alert::Alert;

pub fn render(id: ElementId, value: &DisplayValue, _: &mut Window, _: &mut App) -> AnyElement {
    let name = if value.title.is_empty() { value.text.clone() } else { format!("{}. {}", value.title, value.text) };
    let alert = match value.tone {
        Tone::Neutral => Alert::new("alert", value.text.clone()),
        Tone::Info => Alert::info("alert", value.text.clone()),
        Tone::Success => Alert::success("alert", value.text.clone()),
        Tone::Warning => Alert::warning("alert", value.text.clone()),
        Tone::Danger => Alert::error("alert", value.text.clone()),
    };
    div().id(id).role(Role::Group).aria_label(name).test_support()
        .child(alert.when(!value.title.is_empty(), |alert| alert.title(value.title.clone())))
        .into_any_element()
}
