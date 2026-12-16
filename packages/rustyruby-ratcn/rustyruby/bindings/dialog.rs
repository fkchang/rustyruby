mod ratcn_confirmation {
    use super::ratcn_panel::{Message, State};
    use ratatui::layout::Rect;
    use ratcn::{runtime::DeclareCtx, Button, Dialog};

    pub struct Confirmation {
        pub modal_id: String,
        pub confirm_action: String,
        pub cancel_action: String,
        title: String,
        pub(super) description: String,
    }

    impl Confirmation {
        pub fn new(id: &str, title: String, description: String) -> Self {
            Self {
                modal_id: format!("$confirmation.{id}"),
                confirm_action: format!("{id}.confirm"),
                cancel_action: format!("{id}.cancel"),
                title,
                description,
            }
        }

        fn component(&self) -> Dialog<State, Message> {
            let cancel_id = self.modal_id.clone();
            let confirm_id = self.modal_id.clone();
            let dismiss_id = self.modal_id.clone();
            let mut dialog = Dialog::new()
                .title(self.title.clone())
                .action(
                    "cancel",
                    Button::new("Cancel")
                        .secondary()
                        .on_press(move || Message::DialogAnswer(cancel_id.clone(), false)),
                )
                .action(
                    "confirm",
                    Button::new("Confirm")
                        .on_press(move || Message::DialogAnswer(confirm_id.clone(), true)),
                )
                .on_dismiss(move || Message::DialogAnswer(dismiss_id.clone(), false));
            if !self.description.is_empty() {
                dialog = dialog.description(self.description.clone());
            }
            dialog
        }
    }

    pub fn render(ctx: &mut DeclareCtx<'_, State, Message>, area: Rect) {
        if let Some(dialog) = ctx.state().active_confirmation() {
            ctx.modal(dialog.modal_id.clone(), dialog.component(), area);
        }
    }
}
