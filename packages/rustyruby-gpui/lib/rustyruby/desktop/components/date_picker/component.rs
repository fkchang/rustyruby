use gpui_kit::component::{date_picker::{DatePicker, DatePickerState, DatePickerEvent}, calendar::Date};

struct Control { state: Entity<DatePickerState>, _subscription: Subscription }

pub fn validate(value: &Value) -> Option<String> {
    let Value::Text(text) = value else { return Some("Expected an ISO date string.".into()); };
    if text.is_empty() { return None; }
    match text.parse::<jiff::civil::Date>() {
        Ok(date) if text.len() == 10 && date.to_string() == *text => None,
        _ => Some("Choose a valid date (YYYY-MM-DD).".into()),
    }
}

pub fn create(_: &'static FieldSpec, value: &Value, changed: ComponentChange, window: &mut Window, cx: &mut App) -> Box<dyn FieldControl> {
    let state = cx.new(|cx| DatePickerState::new(window, cx).date_format("%Y-%m-%d"));
    let subscription = cx.subscribe(&state, move |_, event: &DatePickerEvent, cx| {
        let DatePickerEvent::Change(value) = event;
        let text = value.date().format("%Y-%m-%d").map(|date| date.to_string()).unwrap_or_default();
        changed(Value::Text(text), cx);
    });
    let mut control = Control { state, _subscription: subscription };
    control.set_value(value, window, cx);
    Box::new(control)
}

impl FieldControl for Control {
    fn set_value(&mut self, value: &Value, window: &mut Window, cx: &mut App) {
        let date = match value { Value::Text(text) => text.parse::<jiff::civil::Date>().ok(), _ => None };
        self.state.update(cx, |state, cx| state.set_date(Date::Single(date), window, cx));
    }
    fn render(&self, enabled: bool, _: &mut Window, _: &mut App) -> AnyElement {
        DatePicker::new(&self.state).placeholder("Choose date").cleanable(true).disabled(!enabled).into_any_element()
    }
}
