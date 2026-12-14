#[cfg(test)]
mod layout_empty_tests {
    use super::{support::*, Command, Database, DbError, EditorApp, Request};
    use gpui_kit::{Entity, Focusable, Modifiers, MouseButton, Pixels, TestAppContext, VisualTestContext, point, px, size};
    use gpui_kit::base::test_support::texts;
    use gpui_kit::test::{TestQueryExt, TestWindowExt};

    const SEED: &str = "INSERT INTO projects(name,description) VALUES ('Alpha','One');
        INSERT INTO tasks(project_id,title,notes,status,priority,due_on) VALUES
        (1,'First task','','Planned',3,''),(1,'Second task','','Active',1,'');";

    fn select_model(app: &Entity<EditorApp>, cx: &mut VisualTestContext, model: usize) {
        cx.update(|window, cx| app.update(cx, |app, cx| app.switch_model(model, window, cx)));
        cx.run_until_parked();
    }

    fn press(cx: &mut VisualTestContext, key: &str) {
        cx.update(|window, cx| { window.render_frame(cx); window.press(key, cx); });
        cx.run_until_parked();
    }

    #[gpui_kit::test]
    fn fresh_project_empty_works_in_table_or_list(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        cx.update(|window, cx| {
            assert!(window.find("no-records-empty").visible());
            assert!(window.find("no-editor-empty").visible());
            assert!(window.try_find("no-results-empty").is_none());
            let painted = texts(window);
            for title in ["No projects yet", "No editor open"] {
                assert!(painted.iter().any(|text| text.text() == title && text.visible()));
            }
            assert_eq!(window.find("new-record").label(), Some("New project"));
            assert!(window.within("no-records-empty").find("new-record").visible());
            assert!(window.within("no-editor-empty").try_find("new-record").is_none());
            let table = !super::spec("Project").columns.is_empty();
            assert_eq!(window.try_find("table-inner").is_some(), table);
            assert_eq!(window.try_find("records").is_some(), super::RESIZABLE_COMPONENT.is_some());
            window.click("new-record", cx);
        });
        cx.run_until_parked();
        edit(cx, "name", "Local project draft");
        cx.update(|window, cx| {
            let state = app.read(cx);
            let active = state.active_editor().unwrap();
            assert_eq!(active.model(cx), "Project");
            assert_eq!(active.view.read(cx).values().text("name"), "Local project draft");
            assert!(active.baseline.is_none());
            window.render_frame(cx);
            assert!(window.try_find("no-editor-empty").is_none());
        });
        assert_eq!(fixture.read("projects"), "[]");
    }

    #[gpui_kit::test]
    fn task_empty_uses_its_configured_action_and_respects_locks(cx: &mut TestAppContext) {
        let fixture = Fixture::new("INSERT INTO projects(name,description) VALUES ('Alpha','One');");
        let (app, cx) = start(cx, &fixture);
        select_model(&app, cx, 1);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(texts(window).iter().any(|text| text.text() == "Create a task to start planning." && text.visible()));
            assert_eq!(window.find("new-record").label(), Some("New task"));
            app.update(cx, |app, cx| { app.busy = true; app.sync_editing(cx); cx.notify(); });
        });
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find("new-record").disabled(), Some(true));
            window.click("new-record", cx);
        });
        cx.run_until_parked();
        cx.update(|_, cx| app.update(cx, |app, cx| {
            assert!(app.editors.is_empty()); app.busy = false; app.sync_editing(cx); cx.notify();
        }));

        let path = fixture.0.join("tasks.csv");
        std::fs::write(&path, "project_id,title\n1,Reviewed\n").unwrap();
        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![path]));
        settle(&app, cx);
        cx.update(|window, cx| {
            assert!(app.read(cx).review.is_some());
            assert_eq!(window.find("new-record").disabled(), Some(true));
        });
        press(cx, "escape");
        click(cx, "new-record");
        edit(cx, "title", "Local task draft");
        press(cx, "cmd-w");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find("new-record").disabled(), Some(true));
        });
        answer(&app, cx, "Cancel");
        cx.update(|_, cx| {
            let editor = app.read(cx).active_editor().unwrap();
            assert_eq!(editor.model(cx), "Task");
            assert_eq!(editor.view.read(cx).values().text("title"), "Local task draft");
            assert_eq!(app.read(cx).editors.len(), 1);
        });
        assert_eq!(fixture.read("tasks"), "[]");
    }

    #[gpui_kit::test]
    fn clearing_a_no_results_search_restores_rows_and_visible_selection(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        select_model(&app, cx, 1);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unchanged draft");
        let table = cx.update(|_, cx| {
            let table = app.read(cx).tables["Task"].clone();
            table.update(cx, |table, cx| table.set_selected_row(1, cx));
            table
        });
        cx.run_until_parked();
        edit(cx, "search", "not found");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.find("no-results-empty").visible());
            assert!(window.try_find("no-records-empty").is_none());
            assert!(window.find("clear-search").visible());
            assert_eq!(window.find("open-selected").disabled(), Some(true));
            assert!(table.read(cx).selected_row().is_none());
            assert!(!app.read(cx).can_run_action("open_selected", cx));
            let focus = table.read(cx).focus_handle(cx);
            focus.focus(window, cx);
            window.press("enter", cx);
        });
        cx.run_until_parked();
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().model(cx), "Project"));
        press(cx, "cmd-k");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.within("dialog").find_by_label("Open selected").disabled(), Some(true));
        });
        press(cx, "escape");
        click(cx, "clear-search");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("no-results-empty").is_none());
            assert!(window.try_find("clear-search").is_none());
            assert_ne!(window.find("open-selected").disabled(), Some(true));
            let state = app.read(cx);
            assert!(state.search.read(cx).focus_handle(cx).is_focused(window));
            assert_eq!(state.tables["Task"].entity_id(), table.entity_id());
            assert_eq!(table.read(cx).selected_row(), Some(1));
            assert_eq!(state.action_target(None, cx), Some(("Task", 2)));
            assert_eq!(state.active_editor().unwrap().view.read(cx).values().text("name"), "Unchanged draft");
        });
        click(cx, "open-selected");
        cx.update(|_, cx| assert_eq!(app.read(cx).active_editor().unwrap().baseline.as_ref().unwrap().id, 2));
    }

    #[gpui_kit::test]
    fn loading_and_database_errors_replace_empty_presentations(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        let (sender, responses) = std::sync::mpsc::channel();
        cx.update(|_, cx| app.update(cx, |app, _| app.database = Ok(Database { sender })));
        click(cx, "refresh-list");
        cx.update(|window, cx| {
            window.render_frame(cx);
            let app = app.read(cx);
            assert!(app.busy);
            assert_eq!(app.status, "Refreshing records...");
            assert!(window.try_find("no-records-empty").is_none());
            assert!(window.try_find("no-editor-empty").is_none());
        });
        let Request::Records { command: Command::List, reply } = responses.try_recv().unwrap() else { panic!("expected database list request"); };
        reply.send_blocking(Err(DbError::new("storage", "Could not read records."))).unwrap();
        settle(&app, cx);
        cx.update(|window, cx| {
            assert!(app.read(cx).error);
            assert!(window.find("app-error").visible());
            assert!(window.try_find("no-records-empty").is_none());
            assert!(window.try_find("no-editor-empty").is_none());
        });
    }

    fn widths(cx: &mut VisualTestContext) -> [Pixels; 2] {
        cx.update(|window, cx| {
            window.render_frame(cx);
            ["records", "editor"].map(|pane| window.find(pane).bounds().size.width)
        })
    }

    fn drag_to(cx: &mut VisualTestContext, x: Pixels) {
        let start = cx.update(|window, cx| {
            window.render_frame(cx);
            window.find(("resizable-handle", 0usize)).bounds().center()
        });
        let end = point(x, start.y);
        cx.simulate_mouse_down(start, MouseButton::Left, Modifiers::default());
        cx.simulate_mouse_move(point(start.x + px(12.), start.y), Some(MouseButton::Left), Modifiers::default());
        cx.simulate_mouse_move(end, Some(MouseButton::Left), Modifiers::default());
        cx.simulate_mouse_up(end, MouseButton::Left, Modifiers::default());
        cx.run_until_parked();
    }

    #[gpui_kit::test]
    fn dragging_divider_retains_geometry_focus_and_record_state(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        cx.simulate_resize(size(px(1200.), px(800.)));
        cx.run_until_parked();
        let initial = widths(cx);
        assert!(initial[0] >= px(360.) && initial[1] >= px(480.));
        cx.update(|_, cx| {
            let table = app.read(cx).tables["Project"].clone();
            table.update(cx, |table, cx| table.set_selected_row(0, cx));
        });
        cx.run_until_parked();
        select_model(&app, cx, 1);
        cx.update(|_, cx| {
            let table = app.read(cx).tables["Task"].clone();
            table.update(cx, |table, cx| table.set_selected_row(1, cx));
        });
        cx.run_until_parked();
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Keep this draft");
        let (input, table, focus) = cx.update(|window, cx| {
            let state = app.read(cx);
            let input = state.active_editor().unwrap().view.read(cx).inputs["name"].clone();
            let table = state.tables["Task"].clone();
            let focus = input.read(cx).focus_handle(cx);
            assert!(focus.is_focused(window));
            (input, table, focus)
        });

        drag_to(cx, initial[0] + px(100.));
        let resized = widths(cx);
        assert!(resized[0] > initial[0] + px(75.));
        assert!(resized[1] < initial[1] - px(75.));
        cx.update(|window, cx| {
            let state = app.read(cx);
            assert!(focus.is_focused(window));
            assert_eq!(state.active_editor().unwrap().view.read(cx).inputs["name"].entity_id(), input.entity_id());
            assert_eq!(state.tables["Task"].entity_id(), table.entity_id());
            assert_eq!(table.read(cx).selected_row(), Some(1));
        });

        select_model(&app, cx, 0);
        assert_eq!(widths(cx), resized);
        cx.update(|_, cx| assert_eq!(app.read(cx).action_target(None, cx), Some(("Project", 1))));
        select_model(&app, cx, 1);
        cx.update(|_, cx| assert_eq!(app.read(cx).action_target(None, cx), Some(("Task", 2))));
        open(&app, cx, "Task", 2);
        open(&app, cx, "Project", 1);
        edit(cx, "search", "missing");
        click(cx, "clear-search");
        assert_eq!(widths(cx), resized);

        let path = fixture.0.join("tasks.csv");
        std::fs::write(&path, "project_id,title\n1,Imported\n").unwrap();
        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![path]));
        settle(&app, cx);
        click(cx, "dialog-confirm");
        settle(&app, cx);
        assert_eq!(widths(cx), resized);
        assert!(fixture.read("tasks").contains("Imported"));
        cx.update(|_, cx| {
            assert_eq!(input.read(cx).value().as_ref(), "Keep this draft");
            assert_eq!(app.read(cx).action_target(None, cx), Some(("Task", 2)));
        });

        drag_to(cx, px(1180.));
        assert_eq!(widths(cx)[1], px(360.));
        cx.simulate_resize(size(px(1000.), px(700.)));
        cx.run_until_parked();
        let shrunken = widths(cx);
        assert!(shrunken[0] >= px(360.) && shrunken[1] >= px(360.));
        assert_eq!(shrunken[0] + shrunken[1], px(1000.));
        drag_to(cx, px(20.));
        assert_eq!(widths(cx)[0], px(360.));
    }
}
