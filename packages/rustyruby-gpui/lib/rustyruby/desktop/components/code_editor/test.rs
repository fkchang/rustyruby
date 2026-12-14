use super::super::{FieldControl, FieldKind, FieldSpec};
use super::Control;
use gpui_kit::component::highlighter::{HighlightTheme, SyntaxHighlighter};
use gpui_kit::test::TestWindowExt;
use gpui_kit::{
    div, AppContext, Context, Focusable, IntoElement, ParentElement, Render, Styled,
    TestAppContext, VisualTestContext, Window,
};
use std::{cell::RefCell, rc::Rc};

const PLATFORM_FIELD: FieldSpec = FieldSpec {
    key: "source",
    label: "Source",
    kind: FieldKind::Custom("code_editor"),
    language: "ruby",
    emacs: false,
    required: false,
    email: false,
    min: None,
    max: None,
    options: &[],
    searchable: false,
    tooltip: "",
    tooltip_component: "",
};
const EMACS_FIELD: FieldSpec = FieldSpec {
    key: "scratch",
    label: "Scratch",
    emacs: true,
    ..PLATFORM_FIELD
};

const ORIGINAL: &str = "# source\n\tputs '🍀'\n\n";

struct Preview {
    platform: Control,
    emacs: Control,
    editing: bool,
}

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .flex()
            .child(self.platform.render(self.editing, window, cx))
            .child(self.emacs.render(self.editing, window, cx))
    }
}

#[gpui_kit::test]
fn edits_highlight_and_undo_without_reporting_programmatic_loads(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let edits = Rc::new(RefCell::new(Vec::new()));
    let reported = edits.clone();
    let (view, cx) = cx.add_window_view(|window, cx| {
        let capture =
            Rc::new(move |value, _: &mut gpui_kit::App| reported.borrow_mut().push(value));
        Preview {
            platform: Control::new(
                &PLATFORM_FIELD,
                &Value::Text(ORIGINAL.into()),
                capture.clone(),
                window,
                cx,
            ),
            emacs: Control::new(
                &EMACS_FIELD,
                &Value::Text("puts 1".into()),
                capture,
                window,
                cx,
            ),
            editing: true,
        }
    });
    let state = cx.update(|window, cx| {
        let state = view.read(cx).platform.state.clone();
        state.read(cx).focus_handle(cx).focus(window, cx);
        window.render_frame(cx);
        assert_eq!(state.read(cx).value().as_ref(), ORIGINAL);
        state
    });
    assert!(edits.borrow().is_empty());

    let prefix = "1";
    cx.update(|window, cx| {
        window.input(prefix, cx);
    });
    cx.run_until_parked();
    let draft = format!("{prefix}{ORIGINAL}");
    cx.update(|window, cx| {
        let editor = state.read(cx);
        assert_eq!(editor.value().as_ref(), draft);
        assert_eq!(editor.language_name().as_ref(), "ruby");
        let mut lexer = SyntaxHighlighter::new(&editor.language_name());
        lexer.update(None, editor.text(), None);
        let theme = HighlightTheme::default_light();
        assert!(lexer
            .styles(&(0..draft.len()), &*theme)
            .iter()
            .any(|(_, style)| style.color.is_some()));

        view.update(cx, |view, cx| {
            view.platform
                .set_value(&Value::Text(draft.clone()), window, cx)
        });
        window.render_frame(cx);
        window.press(
            if cfg!(target_os = "macos") {
                "cmd-z"
            } else {
                "ctrl-z"
            },
            cx,
        );
        assert_eq!(state.read(cx).value().as_ref(), ORIGINAL);
    });
    assert_eq!(
        edits.borrow().as_slice(),
        [Value::Text(draft), Value::Text(ORIGINAL.into())]
    );
    assert!(validate(&Value::Text("incomplete Ruby (".into())).is_none());
    assert!(validate(&Value::Flag(true)).is_some());
}

#[gpui_kit::test]
fn emacs_commands_are_scoped_and_locked_editor_rejects_edits(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let (view, cx) = cx.add_window_view(|window, cx| {
        let capture = Rc::new(|_, _: &mut gpui_kit::App| {});
        let source = Value::Text("puts 1".into());
        Preview {
            platform: Control::new(&PLATFORM_FIELD, &source, capture.clone(), window, cx),
            emacs: Control::new(&EMACS_FIELD, &source, capture, window, cx),
            editing: true,
        }
    });
    let exercise = |cx: &mut VisualTestContext, emacs, expected| {
        cx.update(|window, cx| {
            let controls = view.read(cx);
            let state = if emacs {
                controls.emacs.state.clone()
            } else {
                controls.platform.state.clone()
            };
            state.update(cx, |editor, cx| editor.set_selected_range(6..6, cx));
            state.read(cx).focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
            window.press("ctrl-u", cx);
            assert_eq!(state.read(cx).value().as_ref(), expected);
        });
    };
    exercise(cx, false, "puts 1");
    exercise(cx, true, "");
    cx.update(|window, cx| {
        view.update(cx, |view, cx| {
            view.editing = false;
            view.emacs.set_editing(false, cx);
        });
        let state = view.read(cx).emacs.state.clone();
        assert!(!state.read(cx).is_editable());
        window.render_frame(cx);
        window.input("ignored", cx);
        assert_eq!(state.read(cx).value().as_ref(), "");
    });
    exercise(cx, false, "puts 1");
}
