use gpui_kit::component::input::{Textarea, TextareaState, NumberInput, NumberInputEvent, NumberStep, StepAction};
use gpui_kit::component::select::{Select, SelectState, SelectEvent};
use gpui_kit::component::combobox::{Combobox, ComboboxState, ComboboxEvent};
use gpui_kit::component::searchable_list::{SearchableListItem, SearchableVec};
use gpui_kit::component::IndexPath;

#[derive(Clone)]
struct Choice { value: String, label: SharedString }
impl SearchableListItem for Choice {
    type Value = String;
    fn title(&self) -> SharedString { self.label.clone() }
    fn value(&self) -> &String { &self.value }
    fn render(&self, _: &mut Window, _: &mut App) -> impl IntoElement {
        gpui_kit::component::label::Label::new(self.label.clone())
    }
}

impl EditorView {
    fn setup_controls(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        for field in self.definition.fields {
            let key = field.key;
            match field.kind {
                FieldKind::Custom(name) => {
                    let weak = cx.weak_entity();
                    let changed: ComponentChange = std::rc::Rc::new(move |value, cx| {
                        let _ = weak.update(cx, |view, cx| {
                            if view.editing { view.values.0.insert(key, value); view.changed(cx); }
                        });
                    });
                    let control = create_field_component(name, field, &self.values.0[key], changed, window, cx);
                    self.custom.insert(key, control);
                }
                FieldKind::Textarea => {
                    let input = cx.new(|cx| TextareaState::new(window, cx).rows(4).placeholder(field.label));
                    self.subscriptions.push(cx.subscribe(&input, move |view, input, event, cx| {
                        if view.editing && matches!(event, InputEvent::Change) {
                            view.values.0.insert(key, Value::Text(input.read(cx).value().to_string())); view.changed(cx);
                        }
                    }));
                    self.textareas.insert(key, input);
                }
                FieldKind::Select => {
                    let items = field.options.iter().map(|value| Choice { value: (*value).into(), label: (*value).into() }).collect::<Vec<_>>();
                    let state = cx.new(|cx| SelectState::new(items, Some(IndexPath::new(0)), window, cx).searchable(false));
                    self.subscriptions.push(cx.subscribe(&state, move |view, _, event, cx| {
                        if !view.editing { return; }
                        if let SelectEvent::Confirm(Some(value)) = event {
                            view.values.0.insert(key, Value::Text(value.clone())); view.changed(cx);
                        }
                    }));
                    self.selects.insert(key, state);
                }
                FieldKind::Reference(target) if field.searchable => {
                    let items = SearchableVec::new(self.relationship_choices(target));
                    let state = cx.new(|cx| ComboboxState::new(items, vec![], window, cx).searchable(true).multiple(false));
                    self.subscriptions.push(cx.subscribe(&state, move |view, _, event, cx| {
                        if !view.editing { return; }
                        if let ComboboxEvent::Change(values) = event {
                            if let Some(value) = values.first() {
                                view.values.0.insert(key, Value::Text(value.clone())); view.changed(cx);
                            }
                        }
                    }));
                    self.combos.insert(key, state);
                }
                FieldKind::Integer => {
                    let input = self.inputs[key].clone();
                    input.update(cx, |input, cx| input.set_step(None::<NumberStep>, window, cx));
                    self.subscriptions.push(cx.subscribe_in(&input, window, move |view, input, event, window, cx| {
                        if !view.editing { return; }
                        let NumberInputEvent::Step(action) = event;
                        let Ok(value) = view.values.text(key).trim().parse::<i64>() else { return; };
                        let next = match action { StepAction::Increment => value.checked_add(1), StepAction::Decrement => value.checked_sub(1) };
                        if let Some(next) = next.filter(|n| field.min.is_none_or(|min| *n >= min) && field.max.is_none_or(|max| *n <= max)) {
                            let value = next.to_string();
                            input.update(cx, |input, cx| input.set_value(value.clone(), window, cx));
                            view.values.0.insert(key, Value::Text(value)); view.changed(cx);
                        }
                    }));
                }
                _ => {}
            }
        }
    }

    fn relationship_choices(&self, target: &str) -> Vec<Choice> {
        self.choices.iter().filter(|record| record.model == target)
            .map(|record| Choice { value: record.id.to_string(), label: record.title().into() }).collect()
    }

    fn update_choices(&mut self, records: &[Record], window: &mut Window, cx: &mut Context<Self>) {
        self.choices = records.to_vec();
        for field in self.definition.fields {
            if let FieldKind::Reference(target) = field.kind {
                if let Some(combo) = self.combos.get(field.key) {
                    let items = SearchableVec::new(self.relationship_choices(target));
                    let value = self.values.text(field.key).to_owned();
                    combo.update(cx, |state, cx| {
                        state.set_items(items, window, cx);
                        state.set_selected_values(&[value], window, cx);
                    });
                }
            }
        }
        cx.notify();
    }

    fn sync_controls(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        for (key, control) in &mut self.custom { control.set_value(&self.values.0[key], window, cx); }
        for (key, input) in &self.textareas {
            if input.read(cx).value().as_ref() != self.values.text(key) {
                input.update(cx, |input, cx| input.set_value(self.values.text(key).to_owned(), window, cx));
            }
        }
        for (key, state) in &self.selects {
            state.update(cx, |state, cx| state.set_selected_value(&self.values.text(key).to_owned(), window, cx));
        }
        for (key, state) in &self.combos {
            state.update(cx, |state, cx| state.set_selected_values(&[self.values.text(key).to_owned()], window, cx));
        }
    }

    fn searchable_reference(&self, field: &FieldSpec, target: &str, cx: &Context<Self>) -> AnyElement {
        let key = field.key;
        let empty = !self.choices.iter().any(|record| record.model == target);
        div().id(key).test_support().flex().flex_col().gap_1().child(field.label)
            .child(Combobox::new(&self.combos[key]).placeholder(format!("Choose {}", field.label.to_lowercase()))
                .search_placeholder(format!("Search {}", spec(target).plural.to_lowercase()))
                .disabled(!self.editing || empty))
            .children(empty.then(|| div().text_sm().text_color(cx.theme().muted_foreground)
                .child(format!("Save a {} first.", spec(target).singular.to_lowercase())))).into_any_element()
    }
}
