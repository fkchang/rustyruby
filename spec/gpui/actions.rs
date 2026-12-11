#[cfg(test)]
mod action_tests {
    use super::{support::*, EditorApp};
    use gpui_kit::{Entity, Modifiers, TestAppContext, VisualTestContext, point, px};
    use gpui_kit::component::{WindowExt, table::{ColumnSort, TableDelegate}};
    use gpui_kit::test::{TestQueryExt, TestWindowExt};

    const SEED: &str = "INSERT INTO projects(name,description) VALUES ('Alpha','First');
        INSERT INTO tasks(project_id,title,notes,status,priority,due_on) VALUES
        (1,'Slow','First task','Planned',5,''),(1,'Fast','Second task','Active',1,'');";

    fn press(cx: &mut VisualTestContext, key: &str) {
        cx.update(|window, cx| { window.render_frame(cx); window.press(key, cx); });
        cx.run_until_parked();
    }

    fn choose_popup(cx: &mut VisualTestContext, label: &str) {
        let point = cx.update(|window, cx| {
            window.render_frame(cx);
            window.within("popup-menu").find_by_label(label).bounds().center()
        });
        cx.simulate_click(point, Modifiers::default());
        cx.run_until_parked();
    }

    fn show_tasks_menu(cx: &mut VisualTestContext) {
        cx.update(|window, cx| { window.render_frame(cx); window.click(("desktop-menu", 0usize), cx); });
        cx.run_until_parked();
    }

    fn assert_task_draft(app: &Entity<EditorApp>, cx: &mut VisualTestContext) {
        cx.update(|_, cx| {
            let state = app.read(cx);
            let editor = state.active_editor().unwrap();
            assert_eq!(editor.model(cx), "Task");
            assert!(editor.baseline.is_none());
            assert_eq!(state.editors.len(), 1);
        });
    }

    #[gpui_kit::test]
    fn menu_availability_and_dispatch_use_the_same_action(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let (app, cx) = start(cx, &fixture);
        show_tasks_menu(cx);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.within("popup-menu").find_by_label("Save").disabled(), Some(true));
        });
        choose_popup(cx, "Save");
        cx.update(|_, cx| assert!(app.read(cx).editors.is_empty()));
        press(cx, "escape");
        show_tasks_menu(cx);
        choose_popup(cx, "New task");
        assert_task_draft(&app, cx);
        assert_eq!(fixture.read("tasks"), before);
    }

    #[gpui_kit::test]
    fn custom_shortcut_replaces_the_implicit_new_record_once(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        press(cx, "cmd-n");
        assert_task_draft(&app, cx);
        press(cx, "cmd-w");
        answer(&app, cx, "Cancel");
        assert_task_draft(&app, cx);
    }

    #[gpui_kit::test]
    fn row_menu_opens_the_clicked_identity_after_sorting_and_filtering(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("projects");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        cx.update(|window, cx| {
            app.update(cx, |app, cx| app.switch_model(1, window, cx));
            let table = app.read(cx).tables["Task"].clone();
            table.update(cx, |table, cx| {
                table.delegate_mut().perform_sort(3, ColumnSort::Ascending, window, cx);
                table.set_selected_row(1, cx);
            });
        });
        cx.run_until_parked();
        for (query, expected) in [(None, 2), (Some("Slow"), 1)] {
            if let Some(query) = query { edit(cx, "search", query); }
            let target = cx.update(|window, cx| {
                window.render_frame(cx);
                window.within("record-browser").find(("row", 0usize)).bounds().origin + point(px(100.), px(5.))
            });
            cx.simulate_mouse_down(target, gpui_kit::MouseButton::Right, Modifiers::default());
            cx.simulate_mouse_up(target, gpui_kit::MouseButton::Right, Modifiers::default());
            cx.run_until_parked();
            choose_popup(cx, "Open selected");
            cx.update(|_, cx| {
                let app = app.read(cx);
                assert_eq!(app.active_editor().unwrap().baseline.as_ref().unwrap().id, expected);
                let draft = app.editors.iter().find(|editor| editor.model(cx) == "Project").unwrap();
                assert_eq!(draft.view.read(cx).values().text("name"), "Unsaved project");
            });
        }
        assert_eq!(fixture.read("projects"), before);
    }

    #[gpui_kit::test]
    fn palette_filters_navigates_and_submits_once_after_closing(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        press(cx, "cmd-k");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find_by_label("Search commands").focused(), Some(true));
            assert_eq!(window.within("dialog").find_by_label("Save").disabled(), Some(true));
            window.input("save", cx);
        });
        cx.run_until_parked();
        press(cx, "enter");
        cx.update(|window, cx| {
            assert!(window.has_active_dialog(cx));
            assert!(app.read(cx).status.is_empty());
            window.press("cmd-a", cx);
            window.input("new", cx);
        });
        cx.run_until_parked();
        let initially_selected = cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.within("dialog").try_find_by_label("Save").is_none());
            assert!(window.within("dialog").find_by_label("New record").visible());
            assert!(window.within("dialog").find_by_label("New task").visible());
            window.within("dialog").find_by_label("New task").selected().unwrap()
        });
        press(cx, "down");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.within("dialog").find_by_label("New task").selected(), Some(!initially_selected));
        });
        press(cx, "up");
        press(cx, "cmd-n");
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.within("dialog").find_by_label("New task").selected(), Some(initially_selected));
            assert!(window.has_active_dialog(cx));
            assert!(app.read(cx).editors.is_empty());
            window.input(" task", cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.within("dialog").try_find_by_label("New record").is_none());
            window.press("enter", cx);
            window.press("enter", cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            assert!(!window.has_active_dialog(cx));
            assert!(app.read(cx).palette_dialog.is_none());
        });
        assert_task_draft(&app, cx);
    }

    #[gpui_kit::test]
    fn palette_escape_keeps_draft_and_restores_previous_focus(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        let focus = cx.update(|window, cx| window.focused(cx).unwrap());
        press(cx, "cmd-k");
        cx.update(|window, cx| { window.render_frame(cx); window.input("save", cx); });
        cx.run_until_parked();
        press(cx, "escape");
        cx.update(|window, cx| {
            assert!(!window.has_active_dialog(cx));
            assert!(focus.is_focused(window));
            let app = app.read(cx);
            assert!(app.palette_dialog.is_none());
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
        });
        assert!(!fixture.read("projects").contains("Unsaved project"));
    }

    #[gpui_kit::test]
    fn shortcuts_and_palette_cannot_bypass_busy_or_import_review(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        cx.update(|_, cx| app.update(cx, |app, _| app.busy = true));
        for key in ["cmd-k", "cmd-n"] { press(cx, key); }
        cx.update(|window, cx| {
            assert!(!window.has_active_dialog(cx));
            app.update(cx, |app, _| { assert!(app.editors.is_empty()); app.busy = false; });
        });
        let path = fixture.0.join("tasks.csv");
        std::fs::write(&path, "project_id,title\n1,Prepared\n").unwrap();
        press(cx, "cmd-i");
        cx.simulate_path_prompt_response(|_| Some(vec![path]));
        settle(&app, cx);
        for key in ["cmd-k", "cmd-n"] { press(cx, key); }
        cx.update(|window, cx| {
            assert!(window.has_active_dialog(cx));
            let app = app.read(cx);
            assert!(app.review.is_some());
            assert!(app.editors.is_empty());
            assert!(app.palette_dialog.is_none());
        });
        press(cx, "escape");
        assert!(!fixture.read("tasks").contains("Prepared"));
    }
}
