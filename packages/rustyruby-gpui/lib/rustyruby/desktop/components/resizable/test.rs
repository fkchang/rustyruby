use super::super::{ContentSlot, ResizableControl, ResizableRequest};
use gpui_kit::{AppContext, Context, Entity, Focusable, IntoElement, Modifiers, MouseButton,
    ParentElement, Pixels, Render, Styled, TestAppContext, VisualTestContext, Window, div, point, px};
use gpui_kit::base::test_support::texts;
use gpui_kit::component::{input::{Input, InputState}, label::Label};
use gpui_kit::test::TestWindowExt;

struct Preview {
    layout: Box<dyn ResizableControl>,
    draft: Entity<InputState>,
    other_model: bool,
    width: Pixels,
}

impl Render for Preview {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let title = if self.other_model { "Other records" } else { "Sample records" };
        div().w(self.width).h(px(280.)).child(self.layout.render("split".into(), ResizableRequest {
            first: ContentSlot { name: "records", content: Label::new(title).into_any_element() },
            second: ContentSlot { name: "editor", content: Input::new(&self.draft).id("draft").into_any_element() },
            first_initial: px(300.),
            first_min: px(240.),
            second_min: px(250.),
        }))
    }
}

fn widths(cx: &mut VisualTestContext) -> [Pixels; 2] {
    cx.update(|window, cx| {
        window.render_frame(cx);
        ["records", "editor"].map(|id| window.find(id).bounds().size.width)
    })
}

fn drag(cx: &mut VisualTestContext, to: Pixels) {
    let start = cx.update(|window, cx| {
        window.render_frame(cx);
        let bounds = window.find(("resizable-handle", 0usize)).bounds();
        point(bounds.center().x, px(190.))
    });
    let end = point(to, start.y);
    cx.simulate_mouse_down(start, MouseButton::Left, Modifiers::default());
    cx.simulate_mouse_move(point(start.x + px(12.), start.y), Some(MouseButton::Left), Modifiers::default());
    cx.simulate_mouse_move(end, Some(MouseButton::Left), Modifiers::default());
    cx.simulate_mouse_up(end, MouseButton::Left, Modifiers::default());
    cx.run_until_parked();
}

#[gpui_kit::test]
fn split_drag_enforces_minima_and_retains_width_and_draft_through_redraw(cx: &mut TestAppContext) {
    cx.update(|cx| {
        gpui_kit::init(cx);
        cx.set_reduce_motion(true);
    });
    let (view, cx) = cx.add_window_view(|window, cx| Preview {
        layout: super::create(cx),
        draft: cx.new(|cx| InputState::new(window, cx)),
        other_model: false,
        width: px(760.),
    });
    cx.run_until_parked();
    assert_eq!(widths(cx), [px(300.), px(460.)]);
    drag(cx, px(420.));
    let resized = widths(cx);
    assert_eq!(resized, [px(420.), px(340.)]);

    cx.update(|window, cx| {
        let draft = view.read(cx).draft.clone();
        let input = draft.read(cx);
        input.focus_handle(cx).focus(window, cx);
        window.render_frame(cx);
        window.input("Draft text", cx);
    });
    cx.run_until_parked();
    cx.update(|_, cx| view.update(cx, |view, cx| {
        view.other_model = true;
        cx.notify();
    }));
    assert_eq!(widths(cx), resized);
    cx.update(|window, cx| {
        let input = view.read(cx).draft.read(cx);
        assert!(input.focus_handle(cx).is_focused(window));
        assert_eq!(input.value().as_ref(), "Draft text");
        assert!(texts(window).iter().any(|item| item.text() == "Other records" && item.visible()));
    });

    drag(cx, px(720.));
    assert_eq!(widths(cx), [px(510.), px(250.)]);
    cx.update(|_, cx| view.update(cx, |view, cx| {
        view.width = px(600.);
        cx.notify();
    }));
    let [browser, editor] = widths(cx);
    assert!(browser >= px(240.) && editor >= px(250.));
    assert_eq!(browser + editor, px(600.));
    drag(cx, px(100.));
    assert_eq!(widths(cx), [px(240.), px(360.)]);
}
