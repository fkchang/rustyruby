use super::super::{ActionItem, ActionItems, native_shortcut};
use gpui_kit::{AppContext, Background, Context, IntoElement, InteractiveElement, Keystroke, Modifiers, MouseButton,
    OperatingSystem, ParentElement, Render, Styled, TestAppContext, TestSupportExt, Window, div, px};
use gpui_kit::base::test_support::texts;
use gpui_kit::component::{ActiveTheme, button::{Button, ButtonVariants}, kbd::Kbd, menu::ContextMenuExt};
use gpui_kit::test::{TestQueryExt, TestWindowExt};
use std::{cell::Cell, rc::Rc};

struct Preview(ActionItems);

#[test]
fn portable_shortcut_resolves_to_command_on_mac_and_control_on_linux() {
    let key = native_shortcut("primary-alt-r");
    for (os, expected) in [(OperatingSystem::Mac, "cmd-alt-r"), (OperatingSystem::Linux, "ctrl-alt-r")] {
        assert_eq!(Keystroke::parse_with_os(&key, os).unwrap(), Keystroke::parse(expected).unwrap());
    }
}

impl Render for Preview {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let items = self.0.clone();
        div().flex().flex_col().gap_4()
            .child(div().flex().gap_4()
                .child(super::render("sample-menu".into(), "Sample actions", items.clone()))
                .child(Button::new("without-caret").label("Sample actions").ghost()))
            .child(div().id("sample-row").test_support().child(
                div().id("sample-row-context").h(px(32.)).child("Sample row")
                    .context_menu(move |menu, _, cx| super::build(menu, items.clone(), cx))))
    }
}

#[gpui_kit::test]
fn dropdown_and_context_menu_share_live_action_availability(cx: &mut TestAppContext) {
    cx.update(|cx| {
        gpui_kit::init(cx);
        cx.set_reduce_motion(true);
    });
    let ran = Rc::new(Cell::new(0));
    let enabled = Rc::new(Cell::new(false));
    let count = ran.clone();
    let available = enabled.clone();
    let provider: ActionItems = Rc::new(move |_| {
        let count = count.clone();
        vec![ActionItem {
            id: "run", label: "Run sample", shortcut: Some("primary-r"), enabled: available.get(),
            run: Rc::new(move |_, _| count.set(count.get() + 1)),
        }]
    });
    let (_, cx) = cx.add_window_view(|window, cx| {
        let view = cx.new(|_| Preview(provider));
        gpui_kit::base::Root::new(view, window, cx)
    });

    cx.update(|window, cx| {
        window.render_frame(cx);
        let trigger = window.find("sample-menu");
        assert_eq!(trigger.label(), Some("Sample actions"));
        assert!(trigger.bounds().size.width > window.find("without-caret").bounds().size.width);
        window.click("sample-menu", cx);
    });
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert_eq!(window.find_by_label("Run sample").disabled(), Some(true));
        let chord = if cfg!(target_os = "macos") { "cmd-r" } else { "ctrl-r" };
        let expected = Kbd::format(&Keystroke::parse(chord).unwrap());
        assert!(texts(window).iter().any(|text| text.text() == expected && text.visible()));
        let muted_hint: Background = cx.theme().tokens.muted.opacity(0.55).into();
        assert!(window.painted_quads().iter().any(|quad| quad.background == muted_hint));
        window.press("enter", cx);
        window.press("escape", cx);
    });
    cx.run_until_parked();
    assert_eq!(ran.get(), 0);

    let row = cx.update(|window, cx| {
        window.render_frame(cx);
        window.find("sample-row").bounds().center()
    });
    for should_run in [false, true] {
        enabled.set(true);
        cx.simulate_mouse_down(row, MouseButton::Right, Modifiers::default());
        cx.simulate_mouse_up(row, MouseButton::Right, Modifiers::default());
        cx.run_until_parked();
        let target = cx.update(|window, cx| {
            window.render_frame(cx);
            let item = window.find_by_label("Run sample");
            assert!(!item.disabled().unwrap_or(false));
            let full_hint: Background = cx.theme().tokens.muted.into();
            assert!(window.painted_quads().iter().any(|quad| quad.background == full_hint));
            item.bounds().center()
        });
        // The open menu retains the old presentation. Activation must check again.
        enabled.set(should_run);
        cx.simulate_click(target, Modifiers::default());
        cx.run_until_parked();
        assert_eq!(ran.get(), u32::from(should_run));
    }
}
