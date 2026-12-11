#[cfg(test)]
mod project_desk_tests {
    use super::{support::*, EditorApp, Tone, Values, Value, spec};
    use gpui_kit::{Entity, TestAppContext, VisualTestContext, Focusable};
    use gpui_kit::base::test_support::texts;
    use gpui_kit::test::{TestWindowExt, TestQueryExt};
    use gpui_kit::component::WindowExt;

    const SEED: &str = "INSERT INTO projects(name,description) VALUES ('Alpha','First'),('Beta','Second'); INSERT INTO tasks(project_id,title,notes,status,priority,due_on) VALUES (1,'Slow','Initial','Planned',5,''),(2,'Fast','Other','Active',1,'');";

    fn type_field(app: &Entity<EditorApp>, cx: &mut VisualTestContext, key: &'static str, value: &str) {
        cx.update(|window, cx| {
            let view = app.read(cx).active_editor().unwrap().view.clone();
            let focus = if let Some(input) = view.read(cx).inputs.get(key) { input.focus_handle(cx) }
                else { view.read(cx).textareas[key].focus_handle(cx) };
            focus.focus(window, cx); window.render_frame(cx);
            window.press("cmd-a", cx); window.input(value, cx);
        });
        cx.run_until_parked();
    }

    #[test]
    fn metadata_validates_choices_and_numeric_bounds() {
        let mut values = Values::defaults(spec("Task"));
        assert_eq!(values.text("priority"), "1"); assert_eq!(values.text("status"), "Planned");
        values.0.insert("title", Value::Text("Task".into())); values.0.insert("project_id", Value::Text("1".into()));
        assert!(values.valid(spec("Task")));
        values.0.insert("priority", Value::Text("6".into())); assert!(!values.valid(spec("Task")));
        values.0.insert("priority", Value::Text("1".into())); values.0.insert("status", Value::Text("Unknown".into()));
        assert!(!values.valid(spec("Task")));
    }

    #[gpui_kit::test]
    fn calendar_loads_edits_clears_reverts_and_saves(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        fixture.sql("UPDATE tasks SET due_on = '2026-09-15' WHERE id = 1");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Task", 1);
        let picker = cx.update(|window, cx| {
            window.render_frame(cx);
            window.elements().into_iter().find(|item| item.value() == Some("2026-09-15") && item.expanded().is_some()).unwrap().path().last().unwrap().clone()
        });
        cx.update(|window, cx| {
            window.click(picker.clone(), cx);
            window.render_frame(cx);
            let day = window.find_by_label("2026-09-16").path().last().unwrap().clone();
            window.click(day, cx);
        });
        cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("due_on"), "2026-09-16"));
        click(cx, "save-record"); settle(&app, cx);
        assert!(fixture.read("tasks").contains("2026-09-16"));
        click(cx, "clean");
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("due_on"), ""));
        click(cx, "revert-record");
        cx.update(|window, cx| {
            assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("due_on"), "2026-09-16");
            window.render_frame(cx);
            assert_eq!(window.find(picker).value(), Some("2026-09-16"));
        });
    }

    #[gpui_kit::test]
    fn multiline_edits_persist_and_emit_success_notification(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED); let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        type_field(&app, cx, "description", "Line one\nLine two");
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("description"), "Line one\nLine two"));
        click(cx, "save-record"); settle(&app, cx);
        assert!(fixture.read("projects").contains("Line one\\nLine two"));
        cx.update(|window, cx| assert!(!window.notifications(cx).is_empty()));
    }

    #[gpui_kit::test]
    fn number_input_steps_exactly_and_blocks_out_of_range_saves(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED); let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Task", 1);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find_by_label("Field help").description(), Some("1 is highest priority."));
        });
        type_field(&app, cx, "priority", "5");
        cx.update(|window, cx| { window.press("up", cx); }); cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("priority"), "5"));
        cx.update(|window, cx| { window.press("down", cx); }); cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("priority"), "4"));
        type_field(&app, cx, "priority", "99"); click(cx, "save-record");
        cx.update(|_, cx| { assert!(app.read(cx).error); assert!(!app.read(cx).busy); });
        assert!(fixture.read("tasks").contains("\"Planned\", 5"));
    }

    #[gpui_kit::test]
    fn status_badges_keep_original_cell_labels_and_sort_order(cx: &mut TestAppContext) {
        use gpui_kit::component::table::{ColumnSort, TableDelegate};

        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        cx.update(|window, cx| {
            app.update(cx, |app, cx| app.switch_model(1, window, cx));
            let table = app.read(cx).tables["Task"].clone();
            let style = &spec("Task").column_styles[0];
            assert_eq!(style.tones, [("Planned", Tone::Neutral), ("Active", Tone::Info), ("Done", Tone::Success)]);
            window.render_frame(cx);
            let painted = texts(window);
            for label in ["Planned", "Active"] {
                assert!(painted.iter().any(|item| item.text() == label && item.visible()));
            }
            table.update(cx, |table, cx| table.delegate_mut().perform_sort(2, ColumnSort::Ascending, window, cx));
            assert_eq!(table.read(cx).delegate().cell_label(0, 2, cx).as_deref(), Some("Active"));
            assert_eq!(table.read(cx).delegate().cell_label(1, 2, cx).as_deref(), Some("Planned"));
        });
    }

    #[gpui_kit::test]
    fn select_and_searchable_combobox_bind_values_and_revert(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED); let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Task", 2);
        click(cx, "status");
        cx.update(|window, cx| { window.render_frame(cx); window.press("down", cx); window.press("enter", cx); });
        cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("status"), "Done"));
        cx.update(|window, cx| {
            let state = app.read(cx).active_editor().unwrap().view.read(cx).combos["project_id"].clone();
            window.render_frame(cx); window.click(("multi-combo-box", state.entity_id()), cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| { window.render_frame(cx); window.input("Alp", cx); });
        cx.run_until_parked();
        cx.update(|_, cx| {
            let state = app.read(cx).active_editor().unwrap().view.read(cx).combos["project_id"].clone();
            assert_eq!(state.read(cx).query(cx).as_ref(), "Alp");
        });
        cx.update(|window, cx| { window.render_frame(cx); window.press("enter", cx); });
        cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("project_id"), "1"));
        click(cx, "revert-record");
        cx.update(|_, cx| {
            let view = app.read(cx).active_editor().unwrap().view.read(cx);
            assert_eq!(view.values().text("project_id"), "2"); assert_eq!(view.values().text("status"), "Active");
            assert_eq!(view.combos["project_id"].read(cx).selected_value().as_deref(), Some("2"));
            assert_eq!(view.selects["status"].read(cx).selected_value().map(String::as_str), Some("Active"));
        });
    }

    #[gpui_kit::test]
    fn table_sorts_numerically_preserves_identity_and_opens_with_enter(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED); let (app, cx) = start(cx, &fixture);
        cx.update(|window, cx| {
            app.update(cx, |app, cx| { app.selected_model = 1; cx.notify(); }); window.render_frame(cx);
            let table = app.read(cx).tables["Task"].clone();
            table.update(cx, |table, cx| table.set_selected_row(0, cx));
        }); cx.run_until_parked();
        let selected = cx.update(|_, cx| app.read(cx).selected_record.unwrap());
        cx.update(|window, cx| {
            let table = app.read(cx).tables["Task"].clone();
            table.update(cx, |table, cx| table.scroll_to_col(3, cx)); window.render_frame(cx);
        });
        let point = cx.update(|window, _| window.within("record-browser").find_by_label("Sort by Priority").bounds().center());
        // Kit cycles unsorted -> descending -> ascending.
        cx.simulate_click(point, gpui_kit::Modifiers::default()); cx.run_until_parked();
        cx.simulate_click(point, gpui_kit::Modifiers::default()); cx.run_until_parked();
        cx.update(|window, cx| {
            let table = app.read(cx).tables["Task"].clone();
            let priorities = table.read(cx).delegate().rows.iter().map(|record| record.values.text("priority").to_owned()).collect::<Vec<_>>();
            assert_eq!(priorities, ["1", "5"]);
            assert_eq!(app.read(cx).selected_record, Some(selected));
            let focus = table.focus_handle(cx); focus.focus(window, cx); window.render_frame(cx); window.press("enter", cx);
        }); cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().baseline.as_ref().unwrap().id, selected.1));
        type_field(&app, cx, "title", "Edited title"); click(cx, "save-record"); settle(&app, cx);
        cx.update(|_, cx| assert!(app.read(cx).tables["Task"].read(cx).delegate().rows.iter().any(|r| r.id == selected.1 && r.values.text("title") == "Edited title")));
        edit(cx, "search", "no match");
        cx.update(|window, cx| app.update(cx, |app, cx| {
            assert!(app.tables["Task"].read(cx).delegate().rows.is_empty());
            app.switch_model(0, window, cx); app.switch_model(1, window, cx);
            assert_eq!(app.tables["Task"].read(cx).delegate().rows.len(), 2);
        }));
    }

    #[gpui_kit::test]
    fn failed_save_keeps_draft_and_emits_error_notification(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED); let original = fixture.read("projects");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 2); type_field(&app, cx, "name", "Alpha");
        click(cx, "save-record"); settle(&app, cx);
        cx.update(|window, cx| {
            assert!(app.read(cx).error); assert!(!window.notifications(cx).is_empty());
            assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("name"), "Alpha");
            window.render_frame(cx);
            let error = format!("Action could not be completed. {}", app.read(cx).status);
            assert_eq!(window.find("app-error").label(), Some(error.as_str()));
        });
        assert_eq!(fixture.read("projects"), original);
    }
}
