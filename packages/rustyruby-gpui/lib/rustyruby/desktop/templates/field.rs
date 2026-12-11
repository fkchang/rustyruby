struct Control { input: Entity<InputState>, _subscription: Subscription }

pub fn validate(value: &Value) -> Option<String> {
    match value { Value::Text(_) => None, _ => Some("Expected text".into()) }
}

pub fn create(field: &'static FieldSpec, value: &Value, changed: ComponentChange, window: &mut Window, cx: &mut App) -> Box<dyn FieldControl> {
    let input = cx.new(|cx| InputState::new(window, cx).placeholder(field.label));
    let subscription = cx.subscribe(&input, move |input, event, cx| {
        if matches!(event, InputEvent::Change) {
            changed(Value::Text(input.read(cx).value().to_string()), cx);
        }
    });
    let mut control = Control { input, _subscription: subscription };
    control.set_value(value, window, cx);
    Box::new(control)
}

impl FieldControl for Control {
    fn set_value(&mut self, value: &Value, window: &mut Window, cx: &mut App) {
        if let Value::Text(text) = value {
            self.input.update(cx, |input, cx| input.set_value(text.clone(), window, cx));
        }
    }
    fn render(&self, enabled: bool, _: &mut Window, _: &mut App) -> AnyElement {
        Input::new(&self.input).disabled(!enabled).into_any_element()
    }
}
