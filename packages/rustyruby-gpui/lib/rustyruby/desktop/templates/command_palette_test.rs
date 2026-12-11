use super::super::{ActionItem, ActionItems, PaletteRequest};
use gpui_kit::{AppContext, Background, Context, FocusHandle, InteractiveElement, Keystroke, Render,
    Styled, TestAppContext, TestSupportExt, Window, div};
use gpui_kit::base::test_support::texts;
use gpui_kit::component::{ActiveTheme, WindowExt, kbd::Kbd};
use gpui_kit::test::{TestQueryExt, TestWindowExt};
use std::{cell::Cell, rc::Rc};

struct Preview(FocusHandle);

impl Render for Preview {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl gpui_kit::IntoElement {
        div().id("previous-focus").test_support().track_focus(&self.0).size_full()
    }
}

#[gpui_kit::test]
fn palette_searches_and_runs_the_selected_command_after_close(cx: &mut TestAppContext) {
    cx.update(|cx| {
        gpui_kit::init(cx);
        cx.set_reduce_motion(true);
    });
    let mut before = None;
    let (_, cx) = cx.add_window_view(|window, cx| {
        let view = cx.new(|cx| {
            let focus = cx.focus_handle();
            before = Some(focus.clone());
            Preview(focus)
        });
        gpui_kit::base::Root::new(view, window, cx)
    });
    let before = before.unwrap();
    cx.update(|window, cx| before.focus(window, cx));
    let selection = Rc::new(Cell::new(None));
    let closed = Rc::new(Cell::new(None));
    let available = Rc::new(Cell::new(true));

    let chosen = selection.clone();
    let active = available.clone();
    let items: ActionItems = Rc::new(move |_| {
        [("alpha", "First sample", true), ("beta", "Second sample", active.get())]
            .into_iter().map(|(id, label, enabled)| {
                let chosen = chosen.clone();
                ActionItem { id, label, shortcut: (id == "beta").then_some("primary-s"), enabled,
                    run: Rc::new(move |window, cx| {
                        assert!(!window.has_active_dialog(cx));
                        assert_eq!(chosen.replace(Some(id)), None);
                    }) }
            }).collect()
    });
    let open = |window: &mut Window, cx: &mut gpui_kit::App| {
        let closed = closed.clone();
        super::open(PaletteRequest {
            items: items.clone(),
            on_close: Rc::new(move |id, _, _| closed.set(Some(id))),
        }, window, cx)
    };
    let first = cx.update(open);
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert!(window.has_active_dialog(cx));
        assert_eq!(window.find_by_label("Search commands").focused(), Some(true));
        window.input("second", cx);
    });
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert!(!window.elements().iter().any(|item| item.label() == Some("First sample")));
        assert!(window.elements().iter().any(|item| item.label() == Some("Second sample")));
        let chord = if cfg!(target_os = "macos") { "cmd-s" } else { "ctrl-s" };
        let expected = Kbd::format(&Keystroke::parse(chord).unwrap());
        assert!(texts(window).iter().any(|text| text.text() == expected && text.visible()));
        let full_hint: Background = cx.theme().tokens.muted.into();
        assert!(window.painted_quads().iter().any(|quad| quad.background == full_hint));
        // Change availability without a redraw, leaving a once-enabled result selected.
        available.set(false);
        window.press("enter", cx);
    });
    cx.run_until_parked();
    assert_eq!(selection.get(), None);
    assert_eq!(closed.get(), None);
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert_eq!(window.find_by_label("Second sample").disabled(), Some(true));
        let muted_hint: Background = cx.theme().tokens.muted.opacity(0.55).into();
        assert!(window.painted_quads().iter().any(|quad| quad.background == muted_hint));
        window.press("escape", cx);
    });
    cx.run_until_parked();
    assert_eq!(closed.get(), Some(first));
    assert_eq!(selection.get(), None);
    cx.update(|window, cx| {
        assert!(!window.has_active_dialog(cx));
        assert!(before.is_focused(window));
    });

    available.set(true);
    let second = cx.update(open);
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.render_frame(cx);
        window.input("second", cx);
    });
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.render_frame(cx);
        window.press("enter", cx);
    });
    cx.run_until_parked();
    assert_eq!(closed.get(), Some(second));
    assert_eq!(selection.get(), Some("beta"));
}
