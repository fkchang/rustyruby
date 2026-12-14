use super::super::{ActionItem, ActionItems, ContentSlot, EmptyAction, EmptyRequest};
use gpui_kit::{Context, IntoElement, Render, TestAppContext, Window};
use gpui_kit::base::test_support::texts;
use gpui_kit::component::label::Label;
use gpui_kit::test::TestWindowExt;
use std::{cell::Cell, rc::Rc};

struct Preview {
    enabled: bool,
    items: ActionItems,
}

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        super::render("sample-empty".into(), EmptyRequest {
            title: "No records yet".into(),
            description: "Create a record to get started.".into(),
            content: Some(ContentSlot {
                name: "supporting-content",
                content: Label::new("This workspace is empty.").into_any_element(),
            }),
            action: Some(EmptyAction {
                element_id: "new-record".into(),
                id: "new_record",
                label: "New sample".into(),
                enabled: self.enabled,
                items: self.items.clone(),
            }),
        }, window, cx)
    }
}

#[gpui_kit::test]
fn empty_renders_named_content_and_rechecks_action_at_activation(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let dispatches = Rc::new(Cell::new(0));
    let available = Rc::new(Cell::new(true));
    let checks = available.clone();
    let ran = dispatches.clone();
    let (view, cx) = cx.add_window_view(|_, _| Preview {
        enabled: true,
        items: Rc::new(move |_| {
            let ran = ran.clone();
            vec![ActionItem {
                id: "new_record", label: "New record", shortcut: None, enabled: checks.get(),
                run: Rc::new(move |_, _| ran.set(ran.get() + 1)),
            }]
        }),
    });
    cx.update(|window, cx| {
        window.render_frame(cx);
        let painted = texts(window);
        for expected in ["No records yet", "Create a record to get started."] {
            assert!(painted.iter().any(|item| item.text() == expected && item.visible()));
        }
        assert!(painted.iter().any(|item| item.text() == "This workspace is empty."
            && item.path().contains(&"supporting-content".into()) && item.visible()));

        assert_eq!(window.find("new-record").label(), Some("New sample"));
        window.click("new-record", cx);
    });
    assert_eq!(dispatches.get(), 1);

    // Guard a button whose visible presentation predates a state change.
    available.set(false);
    cx.update(|window, cx| window.click("new-record", cx));
    assert_eq!(dispatches.get(), 1);

    cx.update(|window, cx| {
        view.update(cx, |view, cx| {
            view.enabled = false;
            cx.notify();
        });
        window.render_frame(cx);
        assert_eq!(window.find("new-record").disabled(), Some(true));
        window.press("enter", cx);
    });
    assert_eq!(dispatches.get(), 1);
}
