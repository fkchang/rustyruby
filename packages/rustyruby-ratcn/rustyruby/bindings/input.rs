mod ratcn_field {
    use super::ratcn_panel::{Message, State};
    use ratatui::layout::Rect;
    use ratcn::{runtime::DeclareCtx, Input};

    const EDIT_PREFIX: &str = "$input.changed.";

    pub fn edit_event(id: &str) -> String {
        format!("{EDIT_PREFIX}{id}")
    }

    pub fn private_event(id: &str) -> bool {
        id.starts_with(EDIT_PREFIX)
    }

    pub fn render(
        ctx: &mut DeclareCtx<'_, State, Message>,
        area: Rect,
        id: &str,
        placeholder: &str,
        submit: &str,
    ) {
        let field_id = id.to_owned();
        let edit_id = id.to_owned();
        let mut input = Input::new().placeholder(placeholder.to_owned()).value(
            move |state: &State| state.field(&field_id),
            move |value| Message::FieldEdit(edit_id.clone(), value),
        );
        if !submit.is_empty() {
            let source = id.to_owned();
            let action = submit.to_owned();
            input = input.on_submit(move || Message::FieldSubmit(source.clone(), action.clone()));
        }
        ctx.component(id.to_owned(), input, area);
    }
}
