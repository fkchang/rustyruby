extern crate gpui_kit as gpui;
use gpui_kit::*;
use gpui_kit::prelude::FluentBuilder;
use gpui_kit::component::{ActiveTheme, Disableable, Selectable};
use gpui_kit::component::button::{Button, ButtonVariants};
use gpui_kit::component::checkbox::Checkbox;
use gpui_kit::component::input::{Input, InputEvent, InputState};
use gpui_kit::component::tab::{Tab, TabBar};
use gpui_kit::component::{WindowExt, notification::Notification};
use std::collections::BTreeMap;

#[derive(Clone, Copy)]
enum FieldKind { Text, Textarea, Select, Boolean, Integer, Reference(&'static str), Custom(&'static str) }
struct FieldSpec {
    key: &'static str, label: &'static str, kind: FieldKind, language: &'static str, emacs: bool, required: bool, email: bool,
    min: Option<i64>, max: Option<i64>, options: &'static [&'static str], searchable: bool, tooltip: &'static str, tooltip_component: &'static str,
}
struct ColumnStyle { key: &'static str, component: &'static str, tones: &'static [(&'static str, Tone)] }
struct Crud { create: bool, update: bool, delete: bool }
struct FormSection { title: &'static str, fields: &'static [&'static str] }
struct EditorSpec {
    model: &'static str, table: &'static str, singular: &'static str, plural: &'static str,
    title: &'static str, fields: &'static [FieldSpec], columns: &'static [&'static str], column_styles: &'static [ColumnStyle],
    details: Option<&'static str>,
    crud: Crud,
    sections: &'static [FormSection], search_label: Option<&'static str>,
    search_fields: Option<&'static [&'static str]>,
    report: Option<ReportSpec>,
}
fn find_spec(model: &str) -> Option<&'static EditorSpec> { EDITORS.iter().find(|editor| editor.model == model) }
fn spec(model: &str) -> &'static EditorSpec { find_spec(model).expect("compiler-checked editor model") }

#[derive(Clone, Debug, PartialEq, Eq)]
enum Value { Text(String), Flag(bool) }
#[derive(Clone, Debug, PartialEq, Eq)]
struct Values(BTreeMap<&'static str, Value>);

impl Values {
    fn defaults(editor: &EditorSpec) -> Self {
        Self(editor.fields.iter().map(|field| (field.key, match field.kind {
            FieldKind::Boolean => Value::Flag(false),
            FieldKind::Integer => Value::Text(0_i64.clamp(field.min.unwrap_or(i64::MIN), field.max.unwrap_or(i64::MAX)).to_string()),
            FieldKind::Select => Value::Text(field.options[0].into()),
            _ => Value::Text(String::new()),
        })).collect())
    }
    fn text(&self, field: &str) -> &str {
        match self.0.get(field) { Some(Value::Text(text)) => text, _ => panic!("expected text field {field}") }
    }
    fn flag(&self, field: &str) -> bool {
        match self.0.get(field) { Some(Value::Flag(value)) => *value, _ => panic!("expected boolean field {field}") }
    }
    fn errors(&self, editor: &EditorSpec) -> BTreeMap<&'static str, String> {
        let mut errors = BTreeMap::new();
        if self.0.len() != editor.fields.len() { errors.insert("__form", "Fields do not match the schema.".into()); }
        for field in editor.fields {
            let error = match (field.kind, self.0.get(field.key)) {
                (FieldKind::Custom(name), Some(Value::Text(value))) => {
                    if field.required && value.trim().is_empty() { Some(format!("Enter {}.", field.label.to_lowercase())) }
                    else { validate_field_component(name, &Value::Text(value.clone())) }
                }
                (FieldKind::Boolean, Some(Value::Flag(_))) => None,
                (FieldKind::Integer, Some(Value::Text(value))) if value.trim().parse::<i64>().is_ok_and(|n|
                    field.min.is_none_or(|min| n >= min) && field.max.is_none_or(|max| n <= max)) => None,
                (FieldKind::Select, Some(Value::Text(value))) if field.options.contains(&value.as_str()) => None,
                (FieldKind::Reference(_), Some(Value::Text(value))) if value.parse::<i64>().is_ok_and(|id| id > 0) => None,
                (FieldKind::Reference(_), _) => Some(format!("Choose a {}.", field.label.to_lowercase())),
                (FieldKind::Text | FieldKind::Textarea, Some(Value::Text(value))) => {
                    if field.required && value.trim().is_empty() { Some(format!("Enter {}.", field.label.to_lowercase())) }
                    else if field.email && !valid_email(value.trim()) { Some("Enter an email such as name@example.com.".into()) }
                    else { None }
                }
                _ => Some(format!("Enter a valid {}.", field.label.to_lowercase())),
            };
            if let Some(error) = error { errors.insert(field.key, error); }
        }
        if errors.is_empty() {
            if let Some(component) = editor.details {
                for (field, message) in validate_record(component, self) {
                    errors.entry(field).or_insert_with(|| message.into());
                }
            }
        }
        errors
    }
    fn valid(&self, editor: &EditorSpec) -> bool { self.errors(editor).is_empty() }
}

fn valid_email(email: &str) -> bool {
    if !email.is_ascii() || email.len() > 254 { return false; }
    let Some((local, domain)) = email.split_once('@') else { return false; };
    if local.is_empty() || local.len() > 64 || local.starts_with('.') || local.ends_with('.') || local.contains("..") { return false; }
    if !local.bytes().all(|b| b.is_ascii_alphanumeric() || b".!#$%&'*+-/=?^_`{|}~".contains(&b)) { return false; }
    let labels: Vec<_> = domain.split('.').collect();
    labels.len() >= 2 && labels.iter().all(|label| !label.is_empty() && label.len() <= 63 &&
        !label.starts_with('-') && !label.ends_with('-') && label.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-'))
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Record { model: &'static str, id: i64, values: Values }
impl Record {
    fn title(&self) -> String {
        let value = self.values.text(spec(self.model).title).trim();
        if value.is_empty() { format!("{} #{}", spec(self.model).singular, self.id) } else { value.into() }
    }
}
#[derive(Clone, Debug)]
struct Change { model: &'static str, before: Option<Record>, values: Values }

struct EditorSession { key: u64, view: Entity<EditorView>, baseline: Option<Record>, _subscription: Subscription }
impl EditorSession {
    fn model(&self, cx: &App) -> &'static str { self.view.read(cx).definition.model }
    fn writable(&self, cx: &App) -> bool {
        let crud = &self.view.read(cx).definition.crud;
        if self.baseline.is_some() { crud.update } else { crud.create }
    }
    fn dirty(&self, cx: &App) -> bool { self.baseline.as_ref().map_or(true, |record| record.values != self.view.read(cx).values()) }
    fn title(&self, cx: &App) -> String {
        let view = self.view.read(cx);
        let name = view.values.text(view.definition.title).trim();
        let title = if name.is_empty() { format!("New {}", view.definition.singular.to_lowercase()) } else { name.into() };
        format!("{}{}", title, if self.dirty(cx) { " *" } else { "" })
    }
}
