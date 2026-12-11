#[cfg(test)]
mod project_tests {
    use super::{support::*, EditorApp, EDITORS, Intent, Values, Value, spec};
    use gpui_kit::{Entity, TestAppContext, VisualTestContext};
    use gpui_kit::test::{TestWindowExt, TestQueryExt};

    const SEED: &str = "INSERT INTO projects(name,description) VALUES ('Launch','First project'), ('Research','Second project'); INSERT INTO tasks(project_id,title,priority,completed) VALUES (1,'First task',2,0);";

    fn new(app: &Entity<EditorApp>, cx: &mut VisualTestContext, model: &str) {
        cx.update(|window, cx| app.update(cx, |app, cx| {
            app.selected_model = EDITORS.iter().position(|editor| editor.model == model).unwrap();
            app.new_record(window, cx);
        }));
        cx.run_until_parked();
    }
    fn choose(app: &Entity<EditorApp>, cx: &mut VisualTestContext, id: i64) {
        cx.update(|_, cx| {
            let view = app.read(cx).active_editor().unwrap().view.clone();
            view.update(cx, |view, cx| view.select_reference("project_id", id, cx));
        });
        cx.run_until_parked();
    }

    #[test]
    fn schema_drives_integer_reference_and_required_validation() {
        let mut values = Values::defaults(spec("Task"));
        assert!(values.errors(spec("Task")).contains_key("title"));
        assert!(values.errors(spec("Task")).contains_key("project_id"));
        values.0.insert("title", Value::Text("Do something".into()));
        values.0.insert("project_id", Value::Text("1".into()));
        values.0.insert("priority", Value::Text("urgent".into()));
        assert!(values.errors(spec("Task")).contains_key("priority"));
        values.0.insert("priority", Value::Text("3".into()));
        assert!(values.valid(spec("Task")));
        values.0.insert("completed", Value::Text("true".into()));
        assert!(!values.valid(spec("Task")), "typed boolean cannot become text");
    }

    #[gpui_kit::test]
    fn creates_project_then_task_with_a_real_project_selector(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        new(&app, cx, "Task"); edit(cx, "title", "Build it");
        let task_key = cx.update(|_, cx| app.read(cx).active.unwrap());
        click(cx, "save-record");
        cx.update(|_, cx| assert!(app.read(cx).error));
        assert_eq!(fixture.read("tasks"), "[]");
        new(&app, cx, "Project"); edit(cx, "name", "Launch"); edit(cx, "description", "Ship the editor DSL");
        click(cx, "save-record"); settle(&app, cx);
        cx.update(|_, cx| app.update(cx, |app, cx| { app.active = Some(task_key); cx.notify(); }));
        click(cx, "project_id");
        let point = cx.update(|window, _| {
            window.find_all_by_role(gpui_kit::Role::MenuItem).into_iter()
                .find(|item| item.label() == Some("Launch")).expect("project option").bounds().center()
        });
        cx.simulate_click(point, gpui_kit::Modifiers::default()); cx.run_until_parked();
        edit(cx, "priority", "3");
        // NumberInput filters letters; an incomplete numeric edit must still be rejected on save.
        cx.update(|window, cx| { window.press("cmd-a", cx); window.press("backspace", cx); });
        cx.run_until_parked(); click(cx, "save-record");
        cx.update(|_, cx| assert!(app.read(cx).error));
        edit(cx, "priority", "3"); click(cx, "completed");
        click(cx, "save-record"); settle(&app, cx);
        assert_eq!(fixture.read("projects"), r#"[[1, "Launch", "Ship the editor DSL"]]"#);
        assert_eq!(fixture.read("tasks"), r#"[[1, 1, "Build it", 3, 1]]"#);
        click(cx, "close-editor"); open(&app, cx, "Task", 1);
        cx.update(|_, cx| {
            let values = app.read(cx).active_editor().unwrap().view.read(cx).values();
            assert_eq!(values.text("project_id"), "1"); assert!(values.flag("completed"));
        });
    }

    #[gpui_kit::test]
    fn model_and_id_define_identity_and_relationships_survive_renames(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1); open(&app, cx, "Task", 1);
        open(&app, cx, "Project", 1); open(&app, cx, "Task", 1);
        cx.update(|_, cx| assert_eq!(app.read(cx).editors.len(), 2));
        choose(&app, cx, 2); click(cx, "save-record"); settle(&app, cx);
        open(&app, cx, "Project", 2); edit(cx, "name", "Renamed research");
        click(cx, "save-record"); settle(&app, cx);
        open(&app, cx, "Task", 1);
        cx.update(|_, cx| {
            let view = app.read(cx).active_editor().unwrap().view.read(cx);
            assert_eq!(view.values().text("project_id"), "2");
            assert!(view.choices.iter().any(|record| record.model == "Project" && record.id == 2 && record.title() == "Renamed research"));
        });
        assert_eq!(fixture.read("tasks"), r#"[[1, 2, "First task", 2, 0]]"#);
        cx.update(|_, cx| app.update(cx, |app, _| app.selected_model = 1));
        edit(cx, "search", "RENAMED");
        cx.update(|_, cx| assert_eq!(app.read(cx).filtered(cx).len(), 1));
    }

    #[gpui_kit::test]
    fn unique_errors_use_the_declared_field_label(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        new(&app, cx, "Project"); edit(cx, "name", "Launch");
        click(cx, "save-record"); settle(&app, cx);
        cx.update(|_, cx| {
            let app = app.read(cx); assert!(app.error);
            assert_eq!(app.status, "Name is already in use. Choose a different value.");
            assert!(app.active_editor().unwrap().baseline.is_none());
        });
    }

    #[gpui_kit::test]
    fn quit_save_across_models_rolls_back_on_foreign_key_failure(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1); edit(cx, "name", "Edited launch");
        new(&app, cx, "Task"); edit(cx, "title", "Pending task"); choose(&app, cx, 2);
        fixture.sql("DELETE FROM projects WHERE id=2;");
        let original = fixture.read("projects");
        cx.update(|window, cx| window.press("cmd-q", cx)); cx.run_until_parked();
        answer(&app, cx, "Save");
        assert_eq!(fixture.read("projects"), original);
        assert_eq!(fixture.read("tasks"), r#"[[1, 1, "First task", 2, 0]]"#);
        cx.update(|_, cx| {
            let app = app.read(cx); assert!(app.error); assert!(!app.exit_ready);
            assert!(app.editors.iter().all(|editor| editor.dirty(cx)));
        });
        choose(&app, cx, 1);
        cx.update(|window, cx| app.update(cx, |app, cx| app.request_intent(Intent::Quit, window, cx)));
        answer(&app, cx, "Save");
        cx.update(|_, cx| assert!(app.read(cx).exit_ready));
        assert_eq!(fixture.read("projects"), r#"[[1, "Edited launch", "First project"]]"#);
        assert_eq!(fixture.read("tasks"), r#"[[1, 1, "First task", 2, 0], [2, 1, "Pending task", 0, 0]]"#);
    }
}
