use gpui_kit::component::menu::{DropdownMenu, PopupMenuItem};
use gpui_kit::base::{StyledExt, TestSupportExt};

struct EditorView {
    definition: &'static EditorSpec,
    values: Values,
    inputs: BTreeMap<&'static str, Entity<InputState>>,
    textareas: BTreeMap<&'static str, Entity<TextareaState>>,
    selects: BTreeMap<&'static str, Entity<SelectState<Vec<Choice>>>>,
    combos: BTreeMap<&'static str, Entity<ComboboxState<SearchableVec<Choice>>>>,
    custom: BTreeMap<&'static str, Box<dyn FieldControl>>,
    errors: BTreeMap<&'static str, String>,
    choices: Vec<Record>,
    editing: bool,
    subscriptions: Vec<Subscription>,
}

impl EditorView {
    fn new(definition: &'static EditorSpec, choices: Vec<Record>, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let values = Values::defaults(definition);
        let mut inputs = BTreeMap::new();
        let mut subscriptions = Vec::new();
        for field in definition.fields {
            if !matches!(field.kind, FieldKind::Text | FieldKind::Integer) { continue; }
            let key = field.key;
            let input = cx.new(|cx| {
                let mut input = InputState::new(window, cx).placeholder(field.label);
                input.set_value(values.text(key).to_owned(), window, cx); input
            });
            subscriptions.push(cx.subscribe(&input, move |view, input, event, cx| {
                if view.editing && matches!(event, InputEvent::Change) {
                    view.values.0.insert(key, Value::Text(input.read(cx).value().to_string()));
                    view.changed(cx);
                }
            }));
            inputs.insert(key, input);
        }
        let errors = values.errors(definition);
        let mut view = Self { definition, values, inputs, errors, choices, editing: true, subscriptions,
            textareas: BTreeMap::new(), selects: BTreeMap::new(), combos: BTreeMap::new(), custom: BTreeMap::new() };
        view.setup_controls(window, cx);
        for field in definition.fields {
            let target = match field.kind {
                FieldKind::Text => view.inputs[field.key].clone().into(),
                FieldKind::Textarea => view.textareas[field.key].clone().into(),
                _ => continue,
            };
            view.subscriptions.push(text_keymap::TextKeymap::new(field.emacs).install(target, cx));
        }
        view
    }
    fn values(&self) -> Values { self.values.clone() }
    fn changed(&mut self, cx: &mut Context<Self>) { self.errors = self.values.errors(self.definition); cx.notify(); }
    fn load_values(&mut self, values: &Values, window: &mut Window, cx: &mut Context<Self>) {
        self.values = values.clone();
        for (key, input) in &self.inputs {
            if input.read(cx).value().as_ref() != self.values.text(key) {
                input.update(cx, |input, cx| input.set_value(self.values.text(key).to_owned(), window, cx));
            }
        }
        self.sync_controls(window, cx);
        self.changed(cx);
    }
    fn select_reference(&mut self, key: &'static str, id: i64, cx: &mut Context<Self>) {
        if !self.editing { return; }
        let Some(field) = self.definition.fields.iter().find(|field| field.key == key) else { return; };
        let FieldKind::Reference(target) = field.kind else { return; };
        if self.choices.iter().any(|record| record.model == target && record.id == id) {
            self.values.0.insert(key, Value::Text(id.to_string())); self.changed(cx);
        }
    }
    fn focus_first(&self, window: &mut Window, cx: &mut App) {
        let field = if self.definition.sections.is_empty() {
            self.definition.fields.iter().find_map(|field| self.inputs.get(field.key))
        } else {
            self.definition.sections.iter().flat_map(|section| section.fields).find_map(|key| self.inputs.get(key))
        };
        if let Some(field) = field {
            field.read(cx).focus_handle(cx).focus(window, cx);
        }
    }
    fn reference(&self, field: &FieldSpec, target: &'static str, cx: &Context<Self>) -> AnyElement {
        let key = field.key;
        let selected = self.values.text(key).parse::<i64>().ok();
        let choices: Vec<_> = self.choices.iter().filter(|record| record.model == target).cloned().collect();
        let label = choices.iter().find(|record| Some(record.id) == selected).map(Record::title)
            .unwrap_or_else(|| if selected.is_some() { "Related record unavailable".into() } else { format!("Choose {}", field.label.to_lowercase()) });
        let weak = cx.weak_entity();
        let empty = choices.is_empty();
        div().flex().flex_col().gap_1().child(field.label)
            .child(Button::new(key).label(label).disabled(!self.editing || empty).dropdown_menu(move |mut menu, _, _| {
                for record in &choices {
                    let weak = weak.clone(); let id = record.id;
                    menu = menu.item(PopupMenuItem::new(record.title()).checked(selected == Some(id)).on_click(move |_, _, cx| {
                        let _ = weak.update(cx, |view, cx| view.select_reference(key, id, cx));
                    }));
                }
                menu
            }))
            .children(empty.then(|| div().text_sm().text_color(cx.theme().muted_foreground)
                .child(format!("Save a {} first, then choose it here.", spec(target).singular.to_lowercase()))))
            .into_any_element()
    }
    fn render_field(&self, field: &FieldSpec, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let key = field.key;
        let control = match field.kind {
            FieldKind::Text => div().flex().flex_col().gap_1().child(field.label)
                .child(Input::new(&self.inputs[key]).id(key).disabled(!self.editing)).into_any_element(),
            FieldKind::Integer => div().id(key).test_support().flex().flex_col().gap_1().child(field.label)
                .child(NumberInput::new(&self.inputs[key]).accessibility_label(field.label).disabled(!self.editing)).into_any_element(),
            FieldKind::Textarea => div().id(key).test_support().flex().flex_col().gap_1().child(field.label)
                .child(Textarea::new(&self.textareas[key]).accessibility_id(key).aria_label(field.label).disabled(!self.editing)).into_any_element(),
            FieldKind::Select => div().flex().flex_col().gap_1().child(field.label)
                .child(Select::new(&self.selects[key]).id(key).accessibility_label(field.label).disabled(!self.editing)).into_any_element(),
            FieldKind::Boolean => Checkbox::new(key).label(field.label).checked(self.values.flag(key)).disabled(!self.editing)
                .on_change(cx.listener(move |view, checked, _, cx| {
                    if view.editing { view.values.0.insert(key, Value::Flag(*checked)); view.changed(cx); }
                })).into_any_element(),
            FieldKind::Reference(target) if field.searchable => self.searchable_reference(field, target, cx),
            FieldKind::Reference(target) => self.reference(field, target, cx),
            FieldKind::Custom(_) => div().id(key).test_support().flex().flex_col().gap_1().child(field.label)
                .child(self.custom[key].render(self.editing, window, cx)).into_any_element(),
        };
        let control = if field.tooltip.is_empty() { control } else {
            decorate_component(field.tooltip_component, (ElementId::from("field-help"), key).into(), control, field.tooltip, window, cx)
        };
        div().flex().flex_col().gap_1().child(control)
            .children(self.errors.get(key).map(|error| div().text_sm().text_color(cx.theme().danger).child(error.clone())))
    }
}

impl Render for EditorView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let mut form = div().id("editor-fields").flex().flex_col().gap_4();
        let definition = self.definition;
        if definition.sections.is_empty() {
            return form.children(definition.fields.iter().map(|field| self.render_field(field, window, cx)));
        }
        for (index, section) in definition.sections.iter().enumerate() {
            let heading = div().id(("form-section-heading", index)).role(Role::Heading).aria_label(section.title)
                .test_support().font_semibold().child(section.title);
            let fields = section.fields.iter().map(|key| {
                let field = definition.fields.iter().find(|field| field.key == *key).expect("compiler-checked section field");
                self.render_field(field, window, cx)
            });
            form = form.child(div().flex().flex_col().gap_3().child(heading).children(fields));
        }
        form
    }
}
