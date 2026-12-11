use gpui_kit::component::progress::Progress;

pub fn render(activity: &Activity, _: &mut Window, _: &mut App) -> AnyElement {
    let percent = if activity.running { activity.percent().min(99.) } else { activity.percent() };
    div().flex().flex_col().gap_1()
        .child(Progress::new("import-progress").value(percent).loading(activity.running && activity.total == 0).accessibility_label("Import progress"))
        .child(activity.label.clone()).into_any_element()
}
