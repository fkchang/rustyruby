use std::rc::Rc;

actions!(editors, [PreviousVirtualRecord, NextVirtualRecord]);

struct VirtualListSpec {
    model: &'static str,
    field: &'static str,
    component: &'static str,
    icon: Option<IconSpec>,
}

struct VirtualRecordList {
    spec: &'static VirtualListSpec,
    control: Box<dyn VirtualListControl>,
    focus: FocusHandle,
    selected: Option<i64>,
}

impl VirtualRecordList {
    fn new(spec: &'static VirtualListSpec, cx: &mut App) -> Self {
        Self {
            spec,
            control: create_virtual_list_component(spec.component, cx),
            focus: cx.focus_handle(),
            selected: None,
        }
    }

    fn label(&self, record: &Record) -> String {
        let text = record.values.text(self.spec.field);
        if text.trim().is_empty() {
            record.title()
        } else {
            text.into()
        }
    }
}

impl EditorApp {
    fn filtering_records(&self, cx: &App) -> bool {
        !self.search.read(cx).value().trim().is_empty() || self.report_state(EDITORS[self.selected_model].model).mode != ReportMode::All
    }

    fn reset_virtual_search_scroll(&self) {
        let model = EDITORS[self.selected_model].model;
        if let Some(list) = self.virtual_lists.get(model) {
            list.control.reset_search_scroll();
        }
    }

    fn move_virtual_selection(&mut self, forward: bool, cx: &mut Context<Self>) {
        if self.locked() {
            return;
        }
        let model = EDITORS[self.selected_model].model;
        let Some(list) = self.virtual_lists.get(model) else {
            return;
        };
        let ids: Vec<_> = self
            .matching_records(model, cx)
            .map(|record| record.id)
            .collect();
        if ids.is_empty() {
            return;
        }
        let previous = list
            .selected
            .and_then(|id| ids.iter().position(|candidate| *candidate == id));
        let index = match (previous, forward) {
            (Some(index), true) => (index + 1).min(ids.len() - 1),
            (Some(index), false) => index.saturating_sub(1),
            (None, true) => 0,
            (None, false) => ids.len() - 1,
        };
        let filtered = self.filtering_records(cx);
        let list = self
            .virtual_lists
            .get_mut(model)
            .expect("active virtual list");
        let id = ids[index];
        list.selected = Some(id);
        self.selected_record = Some((model, id));
        list.control.reveal(index, filtered);
        cx.notify();
    }

    fn activate_virtual_record(
        &mut self,
        target: RecordTarget,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if !action_spec("open_selected")
            .is_some_and(|action| self.action_available(action, Some(target), cx))
            || window.has_active_dialog(cx)
        {
            return;
        }
        let list = self
            .virtual_lists
            .get_mut(target.0)
            .expect("active virtual list");
        list.selected = Some(target.1);
        self.selected_record = Some(target);
        self.dispatch_action("open_selected", Some(target), window, cx);
    }

    fn virtual_record_browser(
        &self,
        definition: &'static EditorSpec,
        records: &[&Record],
        empty: Option<EmptyKind>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let model = definition.model;
        let list = &self.virtual_lists[model];
        let app = cx.weak_entity();
        let content = if let Some(kind) = empty {
            let (component, id, request) = self.record_empty_request(definition, kind, app, cx);
            render_empty_component(component, id.into(), request, window, cx)
        } else {
            let rows: Vec<_> = records
                .iter()
                .map(|record| (record.id, list.label(record)))
                .collect();
            let count = rows.len();
            let locked = self.locked();
            let selected = list.selected;
            let icon = list.spec.icon;
            let render: ListRows = Rc::new(move |range, _, _| {
                range
                    .map(|index| {
                        let (id, label) = &rows[index];
                        let id = *id;
                        let app = app.clone();
                        Button::new(SharedString::from(format!("{model}-{id}")))
                            .w_full()
                            .h_full()
                            .label(label.clone())
                            .when_some(icon, |button, icon| button.icon(build_icon_component(icon)))
                            .tab_stop(false)
                            .selected(selected == Some(id))
                            .disabled(locked)
                            .on_click(move |_, window, cx| {
                                let _ = app.update(cx, |app, cx| {
                                    app.activate_virtual_record((model, id), window, cx)
                                });
                            })
                            .into_any_element()
                    })
                    .collect()
            });
            list.control.render(
                (ElementId::from("virtual-records"), model).into(),
                count,
                self.filtering_records(cx),
                render,
            )
        };
        div()
            .id("record-browser")
            .test_support()
            .flex_1()
            .min_h_0()
            .flex()
            .flex_col()
            .key_context("RecordBrowser VirtualRecordList")
            .track_focus(&list.focus)
            .tab_stop(true)
            .on_action(cx.listener(|app, _: &PreviousVirtualRecord, _, cx| {
                app.move_virtual_selection(false, cx)
            }))
            .on_action(
                cx.listener(|app, _: &NextVirtualRecord, _, cx| {
                    app.move_virtual_selection(true, cx)
                }),
            )
            .child(content)
            .into_any_element()
    }
}
