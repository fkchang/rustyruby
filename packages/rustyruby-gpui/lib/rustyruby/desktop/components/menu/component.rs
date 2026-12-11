use gpui_kit::component::{kbd::Kbd, label::Label, menu::{DropdownMenu, PopupMenu, PopupMenuItem}};

pub fn render(id: ElementId, label: &'static str, items: ActionItems) -> AnyElement {
    Button::new(id).label(label).ghost().dropdown_caret(true)
        .dropdown_menu(move |menu, _, cx| build(menu, items.clone(), cx))
        .into_any_element()
}

pub fn build(menu: PopupMenu, items: ActionItems, cx: &App) -> PopupMenu {
    items(cx).into_iter().fold(menu, |menu, entry| {
        let item = match entry.keystroke(cx) {
            Some(stroke) => PopupMenuItem::element(move |_, _| {
                div().w_full().flex().items_center().justify_between().gap_4()
                    .when(!entry.enabled, |row| row.opacity(0.55))
                    .child(Label::new(entry.label)).child(Kbd::new(stroke.clone()))
            }).accessibility_label(entry.label),
            None => PopupMenuItem::new(entry.label),
        };
        let items = items.clone();
        menu.item(item.disabled(!entry.enabled).on_click(move |_, window, cx| {
            if let Some(action) = current_action(&items, entry.id, cx) {
                (action.run)(window, cx);
            }
        }))
    })
}
