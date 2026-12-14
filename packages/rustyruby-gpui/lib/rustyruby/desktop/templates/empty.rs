use gpui_kit::component::{
    empty::{Empty as KitEmpty, EmptyContent, EmptyDescription, EmptyHeader, EmptyTitle},
    label::Label,
};

pub fn render(id: ElementId, request: EmptyRequest, _: &mut Window, cx: &mut App) -> AnyElement {
    let header = EmptyHeader::new()
        .title(EmptyTitle::new().child(Label::new(request.title)))
        .when(!request.description.is_empty(), |header| header.description(EmptyDescription::new()
            .child(Label::new(request.description).text_color(cx.theme().muted_foreground))));
    let mut empty = KitEmpty::new().header(header);
    if request.content.is_some() || request.action.is_some() {
        let body = EmptyContent::new()
            .children(request.content.map(|slot| div().id(slot.name).child(slot.content)))
            .children(request.action.map(action_button));
        empty = empty.content(body);
    }
    div().id(id).test_support().flex_1().min_h_0().min_w_0().flex().child(empty).into_any_element()
}

fn action_button(action: EmptyAction) -> Button {
    Button::new(action.element_id).label(action.label).primary().disabled(!action.enabled)
        .on_click(move |_, window, cx| {
            if let Some(item) = current_action(&action.items, action.id, cx) {
                (item.run)(window, cx);
            }
        })
}
