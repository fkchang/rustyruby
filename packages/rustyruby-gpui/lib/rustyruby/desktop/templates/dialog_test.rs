use super::super::DialogRequest;
use gpui_kit::{AppContext, Context, IntoElement, ParentElement, Render, Styled, TestAppContext, Window, div};
use gpui_kit::test::TestWindowExt;
use std::{cell::Cell, rc::Rc};

struct Preview;

impl Render for Preview {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div().size_full()
    }
}

#[gpui_kit::test]
fn dialog_blocks_invalid_confirmation_and_delivers_one_action(cx: &mut TestAppContext) {
    cx.update(|cx| {
        gpui_kit::init(cx);
        cx.set_reduce_motion(true);
    });
    let (_, cx) = cx.add_window_view(|window, cx| {
        let view = cx.new(|_| Preview);
        gpui_kit::base::Root::new(view, window, cx)
    });
    let confirmed = Rc::new(Cell::new(0));
    let cancelled = Rc::new(Cell::new(0));
    for allowed in [false, true] {
        cx.update(|window, cx| {
            let confirm = confirmed.clone();
            let cancel = cancelled.clone();
            super::open(DialogRequest {
                title: "Review sample".into(),
                confirm_label: "Apply sample".into(),
                can_confirm: allowed,
                body: Rc::new(|_, _| div().child("Sample details").into_any_element()),
                on_confirm: Rc::new(move |_, _| confirm.set(confirm.get() + 1)),
                on_cancel: Rc::new(move |_, _| cancel.set(cancel.get() + 1)),
            }, window, cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            window.render_frame(cx);
            let button = window.within("dialog").find("dialog-confirm");
            assert_eq!(button.label(), Some("Apply sample"));
            assert_eq!(button.disabled().unwrap_or(false), !allowed);
            if allowed {
                window.within("dialog").click("dialog-confirm", cx);
            } else {
                window.press("enter", cx);
                assert_eq!(confirmed.get(), 0);
                window.press("escape", cx);
            }
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("dialog").is_none());
        });
    }
    assert_eq!(confirmed.get(), 1);
    assert_eq!(cancelled.get(), 1);
}
