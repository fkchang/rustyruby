#[derive(Clone, Copy, PartialEq, Eq)]
enum EmptyKind { NoRecords, NoResults }

struct EmptyOverride {
    model: &'static str,
    state: EmptyKind,
    component: &'static str,
    title: Option<&'static str>,
    description: Option<&'static str>,
    action: Option<&'static str>,
    icon: Option<IconSpec>,
}

impl EditorApp {
    fn record_empty_kind(&self, total: usize, visible: usize) -> Option<EmptyKind> {
        (self.records_ready && visible == 0).then_some(if total == 0 { EmptyKind::NoRecords } else { EmptyKind::NoResults })
    }

    fn record_empty_request(&self, definition: &EditorSpec, kind: EmptyKind, app: WeakEntity<Self>, cx: &App)
        -> (&'static str, &'static str, EmptyRequest) {
        let custom = EMPTY_OVERRIDES.iter().find(|entry| entry.model == definition.model && entry.state == kind);
        let action = custom.and_then(|entry| entry.action);
        let report_filtered = self.report_state(definition.model).mode != ReportMode::All;
        let (element_id, title, description, action_element_id, default_action) = match kind {
            EmptyKind::NoRecords => ("no-records-empty", format!("No {} yet", definition.plural.to_lowercase()),
                format!("Create a {} to get started.", definition.singular.to_lowercase()), "new-record", "new_record"),
            EmptyKind::NoResults => ("no-results-empty", "No matching records".into(),
                if report_filtered { "Change the report filter or clear the search to see more records.".into() }
                else { format!("Clear the search to see all {}.", definition.plural.to_lowercase()) }, "clear-search", "clear_search"),
        };
        let id = action.unwrap_or(default_action);
        let show_action = if kind == EmptyKind::NoRecords { definition.crud.create }
            else { !report_filtered || self.can_run_action(id, cx) };
        let label = if id == "new_record" { format!("New {}", definition.singular.to_lowercase()) }
            else { action_spec(id).expect("compiler-checked empty action").label.into() };
        let request = EmptyRequest {
            title: custom.and_then(|entry| entry.title).map_or(title, String::from),
            description: custom.and_then(|entry| entry.description).map_or_else(
                || if kind == EmptyKind::NoRecords && !show_action { "There are no saved records to open.".into() } else { description }, String::from),
            content: custom.and_then(|entry| entry.icon).map(|icon| ContentSlot {
                name: "empty-state-icon", content: build_icon_component(icon).into_any_element(),
            }),
            action: show_action.then_some(EmptyAction { element_id: action_element_id.into(), id, label,
                enabled: self.can_run_action(id, cx), items: action_items(app, None, None) }),
        };
        (custom.map_or("empty", |entry| entry.component), element_id, request)
    }

    fn clear_search(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.search.update(cx, |input, cx| input.set_value("", window, cx));
        self.refresh_tables(cx);
        self.search.focus_handle(cx).focus(window, cx);
        cx.notify();
    }

    fn render_regions(&self, records: AnyElement, editor: AnyElement) -> AnyElement {
        let Some(layout) = &self.resize_layout else {
            return div().size_full().flex().child(records).child(editor).into_any_element();
        };
        layout.render("desktop-panels".into(), ResizableRequest {
            first: ContentSlot { name: "records", content: records },
            second: ContentSlot { name: "editor", content: editor },
            first_initial: px(540.), first_min: px(360.), second_min: px(360.),
        })
    }
}
