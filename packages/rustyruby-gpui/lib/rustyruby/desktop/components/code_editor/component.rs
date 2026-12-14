use gpui_kit::component::input::{Editor, EditorState};

const CODE_EDITOR_HEIGHT: Pixels = px(308.);

struct Control {
    state: Entity<EditorState>,
    label: &'static str,
    _change: Subscription,
    _keymap: Subscription,
}

pub fn validate(value: &Value) -> Option<String> {
    (!matches!(value, Value::Text(_))).then(|| "Enter source text.".into())
}

pub fn create(
    field: &'static FieldSpec,
    value: &Value,
    changed: ComponentChange,
    window: &mut Window,
    cx: &mut App,
) -> Box<dyn FieldControl> {
    Box::new(Control::new(field, value, changed, window, cx))
}

impl Control {
    fn new(
        field: &'static FieldSpec,
        value: &Value,
        changed: ComponentChange,
        window: &mut Window,
        cx: &mut App,
    ) -> Self {
        let state = cx.new(|cx| EditorState::new(window, cx).language(field.language));
        let change = cx.subscribe(&state, move |state, event: &InputEvent, cx| {
            if matches!(event, InputEvent::Change) {
                changed(Value::Text(state.read(cx).value().to_string()), cx);
            }
        });
        let keymap = text_keymap::TextKeymap::new(field.emacs).install(state.clone().into(), cx);
        let mut control = Self {
            state,
            label: field.label,
            _change: change,
            _keymap: keymap,
        };
        control.set_value(value, window, cx);
        control
    }
}

impl FieldControl for Control {
    fn set_value(&mut self, value: &Value, window: &mut Window, cx: &mut App) {
        let Value::Text(text) = value else {
            return;
        };
        if self.state.read(cx).value().as_ref() != text {
            self.state
                .update(cx, |state, cx| state.set_value(text.clone(), window, cx));
        }
    }

    fn set_editing(&self, enabled: bool, cx: &mut App) {
        self.state
            .update(cx, |state, cx| state.set_readonly(!enabled, cx));
    }

    fn render(&self, enabled: bool, _: &mut Window, _: &mut App) -> AnyElement {
        Editor::new(&self.state)
            .aria_label(self.label)
            .readonly(!enabled)
            .h(CODE_EDITOR_HEIGHT)
            .into_any_element()
    }
}
