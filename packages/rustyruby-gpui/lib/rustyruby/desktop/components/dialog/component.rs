use gpui_kit::component::dialog::{DialogAction, DialogClose, DialogFooter, DialogId};

pub fn open(request: DialogRequest, window: &mut Window, cx: &mut App) -> DialogId {
    window.open_dialog(cx, move |dialog, window, cx| {
        let confirm = request.on_confirm.clone();
        let cancel = request.on_cancel.clone();
        let allowed = request.can_confirm;
        let confirm_button = Button::new("dialog-confirm").label(request.confirm_label.clone())
            .primary().disabled(!allowed);
        dialog.title(request.title.clone()).w(px(720.)).max_w(px(800.)).overlay_closable(false)
            .on_ok(move |_, window, cx| {
                if allowed { confirm(window, cx); }
                allowed
            })
            .on_cancel(move |_, window, cx| {
                cancel(window, cx);
                true
            })
            .child((request.body)(window, cx))
            .footer(DialogFooter::new()
                .child(div().id("dialog-cancel").test_support().child(DialogClose::new()
                    .trigger(|button| button.label("Cancel").accessibility_label("Cancel"))))
                .child(DialogAction::new().child(confirm_button)))
    })
}
