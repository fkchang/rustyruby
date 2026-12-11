use gpui_kit::component::label::Label;

pub fn render(id: ElementId, value: &DisplayValue, _: &mut Window, _: &mut App) -> AnyElement {
    div().id(id).flex().flex_col()
        .when(!value.title.is_empty(), |display| display.child(Label::new(value.title.clone())))
        .child(Label::new(value.text.clone())).into_any_element()
}
