mod ratcn_field {
    use super::ratcn_panel::{Message, State};
    use ratatui::layout::Rect;
    use ratcn::{runtime::DeclareCtx, Input, InputState, TextArea, TextAreaState};

    pub enum Editor {
        Single(InputState),
        Multi(TextAreaState),
    }

    impl Editor {
        pub fn new(value: &str, multiline: bool) -> Self {
            if multiline {
                Self::Multi(TextAreaState::new(value))
            } else {
                Self::Single(InputState::new(value))
            }
        }

        pub fn matches(&self, value: &str, multiline: bool) -> bool {
            match self {
                Self::Single(state) => !multiline && state.value() == value,
                Self::Multi(state) => {
                    multiline
                        && state
                            .lines()
                            .iter()
                            .map(String::as_str)
                            .eq(value.split('\n'))
                }
            }
        }

        pub fn value(&self) -> String {
            match self {
                Self::Single(state) => state.value().to_owned(),
                Self::Multi(state) => state.value(),
            }
        }

        pub fn same_text(&self, other: &Self) -> bool {
            match (self, other) {
                (Self::Single(left), Self::Single(right)) => left.value() == right.value(),
                (Self::Multi(left), Self::Multi(right)) => left.lines() == right.lines(),
                _ => false,
            }
        }
    }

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
            move |state: &State| {
                let Editor::Single(editor) = state.field(&field_id) else {
                    unreachable!("single-line field")
                };
                editor
            },
            move |value| Message::FieldEdit(edit_id.clone(), Editor::Single(value)),
        );
        if !submit.is_empty() {
            let source = id.to_owned();
            let action = submit.to_owned();
            input = input.on_submit(move || Message::FieldSubmit(source.clone(), action.clone()));
        }
        ctx.component(id.to_owned(), input, area);
    }

    pub fn render_multiline(
        ctx: &mut DeclareCtx<'_, State, Message>,
        area: Rect,
        id: &str,
        placeholder: &str,
    ) {
        let field_id = id.to_owned();
        let edit_id = id.to_owned();
        ctx.component(
            id.to_owned(),
            TextArea::new().placeholder(placeholder.to_owned()).value(
                move |state: &State| {
                    let Editor::Multi(editor) = state.field(&field_id) else {
                        unreachable!("multiline field")
                    };
                    editor
                },
                move |value| Message::FieldEdit(edit_id.clone(), Editor::Multi(value)),
            ),
            area,
        );
    }
}
