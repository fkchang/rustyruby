#[cfg(test)]
mod roster_tests {
    use super::{support::*, EditorApp};
    use gpui_kit::component::WindowExt;
    use gpui_kit::test::TestWindowExt;
    use gpui_kit::{Entity, Focusable, TestAppContext, VisualTestContext};

    const SEED: &str = "INSERT INTO crew_members(id, name, role, department, hours) VALUES
        (1, 'Ada', 'Engineer', 'Engineering', 12), (2, 'Grace', 'Captain', 'Operations', 2), (3, 'Matz', 'Designer', 'Design', 7);";

    #[gpui_kit::test]
    fn shift_report_is_visible_and_accessible(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (_, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        cx.update(|window, cx| {
            window.render_frame(cx);
            let painted = gpui_kit::base::test_support::texts(window);
            assert!(painted.iter().any(|item| item.text() == "Shift report" && item.visible()),
                "the roster did not display the Shift report");
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            for text in ["Shift report", "All", "Overtime", "Regular", "Group by Department"] {
                assert!(tree.contains(text), "missing accessible {text}");
            }
        });
    }

    #[gpui_kit::test]
    fn report_tracks_search_filters_grouping_save_and_confirmed_delete(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        fixture.sql("UPDATE crew_members SET hours=CASE id WHEN 1 THEN 39 WHEN 2 THEN 40 ELSE 45 END;
            INSERT INTO crew_members VALUES (4, 'Nora', 'Analyst', 'Design', 50);");
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        assert_eq!(report_text(cx), ["Total · Members 4 · Hours 174 · Overtime hours 15"]);
        click(cx, "report-group");
        assert_eq!(report_text(cx), [
            "Total · Members 4 · Hours 174 · Overtime hours 15",
            "Design · Members 2 · Hours 95 · Overtime hours 15",
            "Engineering · Members 1 · Hours 39 · Overtime hours 0",
            "Operations · Members 1 · Hours 40 · Overtime hours 0",
        ]);

        edit(cx, "search", "Design");
        click(cx, "report-regular");
        assert_eq!(report_text(cx), ["Total · Members 0 · Hours 0 · Overtime hours 0"]);
        assert!(ids(&app, cx).is_empty());
        click(cx, "report-overtime");
        assert_eq!(ids(&app, cx), [3, 4]);
        assert_eq!(report_text(cx), [
            "Total · Members 2 · Hours 95 · Overtime hours 15",
            "Design · Members 2 · Hours 95 · Overtime hours 15",
        ]);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(window.find("report-overtime").checked(), Some(true));
            assert_eq!(window.find("report-group").checked(), Some(true));
        });

        edit(cx, "search", "Matz");
        focus_table(&app, cx);
        press(cx, "down");
        press(cx, "enter");
        assert_eq!(selected(&app, cx), Some(("CrewMember", 3)));
        edit_hours(&app, cx, "38");
        assert_eq!(report_text(cx)[0], "Total · Members 1 · Hours 45 · Overtime hours 5");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(report_text(cx), ["Total · Members 0 · Hours 0 · Overtime hours 0"]);
        assert!(ids(&app, cx).is_empty());
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(app.action_target(None, cx).is_none(), "filtered selection remained actionable");
            assert_eq!(app.active_editor().unwrap().baseline.as_ref().unwrap().id, 3);
        });
        click(cx, "report-regular");
        assert_eq!(ids(&app, cx), [3]);
        assert_eq!(report_text(cx)[0], "Total · Members 1 · Hours 38 · Overtime hours 0");
        click(cx, "delete-record");
        answer(&app, cx, "Delete");
        assert_eq!(report_text(cx), ["Total · Members 0 · Hours 0 · Overtime hours 0"]);
        assert!(!fixture.read("crew_members").contains("Matz"));
    }

    #[gpui_kit::test]
    fn report_preserves_totals_beyond_the_storage_integer_range(cx: &mut TestAppContext) {
        let fixture = Fixture::new("INSERT INTO crew_members VALUES
            (1, 'Ada', 'Engineer', 'Engineering', 9223372036854775807),
            (2, 'Grace', 'Captain', 'Engineering', 9223372036854775807);");
        let (_, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        click(cx, "report-overtime");
        click(cx, "report-group");
        assert_eq!(report_text(cx), [
            "Total · Members 2 · Hours 18446744073709551614 · Overtime hours 18446744073709551534",
            "Engineering · Members 2 · Hours 18446744073709551614 · Overtime hours 18446744073709551534",
        ]);
    }

    fn report_text(cx: &mut VisualTestContext) -> Vec<String> {
        cx.update(|window, cx| {
            window.render_frame(cx);
            let mut lines: Vec<_> = gpui_kit::base::test_support::texts(window).into_iter()
                .filter(|item| item.visible() && item.text().contains(" · Members ")).collect();
            lines.sort_by_key(|item| item.bounds().origin.y);
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            lines.into_iter().map(|item| {
                assert!(tree.contains(item.text()), "missing accessible {}", item.text());
                item.text().to_owned()
            }).collect()
        })
    }

    fn focus_table(app: &Entity<EditorApp>, cx: &mut VisualTestContext) {
        cx.update(|window, cx| {
            let focus = app.read(cx).tables["CrewMember"].focus_handle(cx);
            focus.focus(window, cx);
            window.render_frame(cx);
        });
    }

    fn press(cx: &mut VisualTestContext, key: &str) {
        cx.update(|window, cx| window.press(key, cx));
        cx.run_until_parked();
    }

    fn ids(app: &Entity<EditorApp>, cx: &mut VisualTestContext) -> Vec<i64> {
        cx.update(|_, cx| {
            app.read(cx).tables["CrewMember"]
                .read(cx)
                .delegate()
                .rows
                .iter()
                .map(|row| row.id)
                .collect()
        })
    }

    fn edit_hours(app: &Entity<EditorApp>, cx: &mut VisualTestContext, value: &str) {
        cx.update(|window, cx| {
            let view = app.read(cx).active_editor().unwrap().view.clone();
            let input = view.read(cx).inputs["hours"].clone();
            input.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
            window.press(
                if cfg!(target_os = "macos") {
                    "cmd-a"
                } else {
                    "ctrl-a"
                },
                cx,
            );
            window.input(value, cx);
        });
        cx.run_until_parked();
    }

    fn selected(
        app: &Entity<EditorApp>,
        cx: &mut VisualTestContext,
    ) -> Option<(&'static str, i64)> {
        cx.update(|_, cx| app.read(cx).selected_record)
    }

    #[gpui_kit::test]
    fn crew_screen_places_the_search_and_form_labels_in_the_native_window(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        open(&app, cx, "CrewMember", 2);
        cx.update(|window, cx| {
            window.render_frame(cx);
            let labels = gpui_kit::base::test_support::texts(window);
            let position = |text: &str| {
                labels.iter().find(|label| label.text() == text && label.visible())
                    .unwrap_or_else(|| panic!("missing visible screen label {text}"))
                    .bounds().origin.y
            };
            let search = position("Search crew");
            assert!(position("Crew Roster") < search);
            let identity = window.find(("form-section-heading", 0usize)).bounds().origin.y;
            let assignment = window.find(("form-section-heading", 1usize)).bounds().origin.y;
            assert!(identity < window.find("name").bounds().origin.y);
            assert!(window.find("role").bounds().origin.y < assignment);
            assert!(assignment < window.find("department").bounds().origin.y);
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            for label in ["Search crew", "Identity", "Assignment"] {
                assert!(tree.contains(label), "missing accessible {label}");
            }
        });
    }

    #[gpui_kit::test]
    fn table_keyboard_sort_and_edit_keep_the_selected_identity(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        focus_table(&app, cx);
        press(cx, "down");
        press(cx, "down");
        cx.update(|_, cx| assert_eq!(app.read(cx).selected_record, Some(("CrewMember", 2))));
        press(cx, "alt-3");
        assert_eq!(ids(&app, cx), [2, 1, 3]);
        press(cx, "alt-4");
        assert_eq!(ids(&app, cx), [1, 3, 2]);
        press(cx, "alt-4");
        assert_eq!(ids(&app, cx), [2, 3, 1]);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert_eq!(app.read(cx).selected_record, Some(("CrewMember", 2)));
            assert_eq!(
                app.read(cx).tables["CrewMember"].read(cx).selected_row(),
                Some(0)
            );
        });
        press(cx, "enter");
        cx.update(|_, cx| {
            assert_eq!(
                app.read(cx)
                    .active_editor()
                    .unwrap()
                    .baseline
                    .as_ref()
                    .unwrap()
                    .id,
                2
            )
        });
    }

    #[gpui_kit::test]
    fn sorting_and_reload_keep_identity_when_a_numeric_save_ties_another_row(
        cx: &mut TestAppContext,
    ) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        focus_table(&app, cx);
        press(cx, "down");
        press(cx, "down");
        press(cx, "alt-4");
        press(cx, "alt-4");
        press(cx, "enter");
        edit_hours(&app, cx, "12");
        press(cx, "alt-4");
        assert_eq!(ids(&app, cx), [2, 3, 1], "sort leaked into Hours input");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(fixture.read("crew_members"), "[[1, \"Ada\", \"Engineer\", \"Engineering\", 12], [2, \"Grace\", \"Captain\", \"Operations\", 12], [3, \"Matz\", \"Designer\", \"Design\", 7]]");
        assert_eq!(ids(&app, cx), [3, 1, 2]);
        assert_eq!(selected(&app, cx), Some(("CrewMember", 2)));
        click(cx, "close-editor");
        cx.update(|window, cx| {
            let table = &app.read(cx).tables["CrewMember"];
            assert!(table.focus_handle(cx).is_focused(window));
            assert_eq!(table.read(cx).selected_row(), Some(2));
        });
        press(cx, "enter");
        cx.update(|_, cx| {
            assert_eq!(
                app.read(cx)
                    .active_editor()
                    .unwrap()
                    .baseline
                    .as_ref()
                    .unwrap()
                    .id,
                2
            )
        });
        click(cx, "close-editor");
        click(cx, "refresh-list");
        settle(&app, cx);
        assert_eq!(ids(&app, cx), [3, 1, 2]);
        assert_eq!(selected(&app, cx), Some(("CrewMember", 2)));
        focus_table(&app, cx);
        press(cx, "alt-4");
        assert_eq!(ids(&app, cx), [1, 2, 3]);
    }

    #[gpui_kit::test]
    fn roster_protects_dirty_edits_and_never_opens_a_filtered_out_selection(
        cx: &mut TestAppContext,
    ) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        let stored = fixture.read("crew_members");
        focus_table(&app, cx);
        press(cx, "down");
        press(cx, "enter");
        edit_hours(&app, cx, "-1");
        click(cx, "save-record");
        cx.update(|_, cx| assert!(app.read(cx).error));
        assert_eq!(fixture.read("crew_members"), stored);

        click(cx, "close-editor");
        answer(&app, cx, "Cancel");
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert_eq!(
                app.active_editor()
                    .unwrap()
                    .view
                    .read(cx)
                    .values()
                    .text("hours"),
                "-1"
            );
        });
        click(cx, "revert-record");
        cx.update(|_, cx| {
            assert_eq!(
                app.read(cx)
                    .active_editor()
                    .unwrap()
                    .view
                    .read(cx)
                    .values()
                    .text("hours"),
                "12"
            )
        });
        click(cx, "close-editor");
        edit(cx, "search", "Design");
        assert_eq!(ids(&app, cx), [3]);
        focus_table(&app, cx);
        press(cx, "enter");
        cx.update(|_, cx| assert!(app.read(cx).active_editor().is_none()));
        edit(cx, "search", "no visible member");
        click(cx, "clear-search");
        assert_eq!(selected(&app, cx), Some(("CrewMember", 1)));
        focus_table(&app, cx);
        press(cx, "enter");
        cx.update(|_, cx| {
            assert_eq!(
                app.read(cx)
                    .active_editor()
                    .unwrap()
                    .baseline
                    .as_ref()
                    .unwrap()
                    .id,
                1
            )
        });
        assert_eq!(fixture.read("crew_members"), stored);
    }

    #[gpui_kit::test]
    fn sample_csv_imports_the_three_roster_members_after_review(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let path = fixture.0.join("sample_crew.csv");
        std::fs::write(&path, super::SAMPLE_CSV).unwrap();
        let (app, cx) = start(cx, &fixture);

        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![path]));
        settle(&app, cx);
        cx.update(|window, cx| assert!(window.has_active_dialog(cx)));
        assert_eq!(fixture.read("crew_members"), "[]");
        click(cx, "dialog-confirm");
        settle(&app, cx);
        assert_eq!(fixture.read("crew_members"),
            "[[1, \"Ada\", \"Engineer\", \"Engineering\", 12], [2, \"Grace\", \"Captain\", \"Operations\", 2], [3, \"Matz\", \"Designer\", \"Design\", 7]]");
    }

    #[gpui_kit::test]
    fn upgraded_database_maps_appended_department_by_name_when_saving_and_reopening(
        cx: &mut TestAppContext,
    ) {
        let fixture = Fixture::new("");
        fixture.sql("
            DROP TABLE crew_members;
            CREATE TABLE crew_members (id INTEGER PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL, hours INTEGER NOT NULL);
            INSERT INTO crew_members VALUES (2, 'Grace', 'Captain', 2);
            ALTER TABLE crew_members ADD COLUMN department TEXT NOT NULL DEFAULT 'Unassigned';
        ");
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "CrewMember", 2);
        cx.update(|_, cx| {
            let values = app.read(cx).active_editor().unwrap().view.read(cx).values();
            assert_eq!(values.text("hours"), "2");
            assert_eq!(values.text("department"), "Unassigned");
        });
        edit(cx, "department", " ");
        click(cx, "save-record");
        cx.update(|_, cx| assert!(app.read(cx).error));
        assert_eq!(
            fixture.read("crew_members"),
            "[[2, \"Grace\", \"Captain\", 2, \"Unassigned\"]]"
        );
        edit(cx, "department", "Operations");
        edit_hours(&app, cx, "14");
        click(cx, "save-record");
        settle(&app, cx);
        click(cx, "close-editor");
        click(cx, "refresh-list");
        settle(&app, cx);
        open(&app, cx, "CrewMember", 2);
        cx.update(|_, cx| {
            let editor = app.read(cx).active_editor().unwrap();
            assert_eq!(editor.baseline.as_ref().unwrap().id, 2);
            let values = editor.view.read(cx).values();
            assert_eq!(values.text("hours"), "14");
            assert_eq!(values.text("department"), "Operations");
        });
        assert_eq!(
            fixture.read("crew_members"),
            "[[2, \"Grace\", \"Captain\", 14, \"Operations\"]]"
        );
    }

    fn saved_overtime_text(cx: &mut VisualTestContext, hours: i64, overtime: &str) {
        cx.update(|window, cx| {
            window.render_frame(cx);
            let painted = gpui_kit::base::test_support::texts(window);
            let tree = window
                .debug_a11y_tree_json()
                .expect("active accessibility tree");
            assert!(tree.contains("Saved values"));
            for expected in [
                format!("Overtime hours: {hours}"),
                format!("Overtime: {overtime}"),
            ] {
                assert!(
                    painted
                        .iter()
                        .any(|item| item.text() == expected && item.visible()),
                    "missing {expected}"
                );
                assert!(tree.contains(&expected), "missing accessible {expected}");
            }
        });
    }

    #[gpui_kit::test]
    fn read_only_overtime_tracks_the_saved_record_and_reopens_with_the_same_result(
        cx: &mut TestAppContext,
    ) {
        let fixture = Fixture::new(SEED);
        fixture.sql(
            "UPDATE crew_members SET hours=CASE id WHEN 1 THEN 39 WHEN 2 THEN 40 ELSE 45 END;",
        );
        let (app, cx) = start(cx, &fixture);

        cx.simulate_accessibility_activation();
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.is_a11y_active());
        });
        for (id, hours, overtime) in [(1, 0, "false"), (2, 0, "false"), (3, 5, "true")] {
            open(&app, cx, "CrewMember", id);
            saved_overtime_text(cx, hours, overtime);
            if id != 3 {
                click(cx, "close-editor");
            }
        }

        edit_hours(&app, cx, "40");
        saved_overtime_text(cx, 5, "true");
        click(cx, "save-record");
        settle(&app, cx);
        saved_overtime_text(cx, 0, "false");
        click(cx, "close-editor");
        click(cx, "refresh-list");
        settle(&app, cx);
        open(&app, cx, "CrewMember", 3);
        saved_overtime_text(cx, 0, "false");
    }

    #[gpui_kit::test]
    fn overtime_rule_preserves_an_invalid_draft_and_highlights_only_saved_overtime(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        open(&app, cx, "CrewMember", 2);
        edit(cx, "department", "  uNaSsIgNeD  ");
        edit_hours(&app, cx, "40");
        click(cx, "save-record");
        settle(&app, cx);
        let before = fixture.read("crew_members");
        assert!(before.contains("[2, \"Grace\", \"Captain\", \"  uNaSsIgNeD  \", 40]"));
        overtime_highlight(cx, false);

        edit_hours(&app, cx, "41");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(fixture.read("crew_members"), before, "invalid draft was saved");
        cx.update(|_, cx| {
            let app = app.read(cx);
            let editor = app.active_editor().unwrap();
            assert!(app.error && editor.dirty(cx));
            let view = editor.view.read(cx);
            assert_eq!(view.values().text("hours"), "41");
            assert_eq!(view.errors["department"], "Choose a department for overtime.");
        });
        overtime_highlight(cx, false);

        edit(cx, "department", "Operations");
        click(cx, "save-record");
        settle(&app, cx);
        assert!(fixture.read("crew_members").contains("[2, \"Grace\", \"Captain\", \"Operations\", 41]"));
        overtime_highlight(cx, true);
        edit_hours(&app, cx, "40");
        overtime_highlight(cx, true);
        click(cx, "save-record");
        settle(&app, cx);
        overtime_highlight(cx, false);
    }

    fn overtime_highlight(cx: &mut VisualTestContext, expected: bool) {
        cx.update(|window, cx| {
            window.render_frame(cx);
            let label = "Overtime shift";
            let painted = gpui_kit::base::test_support::texts(window);
            assert_eq!(painted.iter().any(|item| item.text() == label && item.visible()), expected);
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            assert_eq!(tree.contains(label), expected);
        });
    }

    #[gpui_kit::test]
    fn csv_preview_and_transaction_reject_unassigned_overtime(cx: &mut TestAppContext) {
        use super::{Activity, Command, ImportJob};
        use std::sync::{atomic::AtomicBool, Arc};

        let fixture = Fixture::new("");
        let path = fixture.0.join("overtime.csv");
        std::fs::write(&path, "name,role,department,hours\nGrace,Captain,Unassigned,40\nMatz,Designer, unASSIGNED ,41\n").unwrap();
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![path]));
        settle(&app, cx);

        let response = cx.update(|window, cx| {
            window.render_frame(cx);
            let app = app.read(cx);
            let review = &app.review.as_ref().unwrap().result;
            assert!(!review.valid());
            assert_eq!(review.issues, ["Row 3: Choose a department for overtime."]);
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            assert!(tree.contains("Choose a department for overtime."));
            let (progress, _) = async_channel::bounded::<Activity>(1);
            let job = ImportJob { cancelled: Arc::new(AtomicBool::new(false)), progress };
            app.database.as_ref().unwrap().send(Command::ImportSnapshot { changes: review.changes.clone(), job }).unwrap()
        });
        click(cx, "dialog-confirm");
        cx.update(|_, cx| assert!(app.read(cx).review.is_some()));

        // The write boundary rejects this batch even when called independently of review.
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(10);
        let result = loop {
            match response.try_recv() {
                Ok(result) => break result,
                Err(async_channel::TryRecvError::Empty) if std::time::Instant::now() < deadline => {
                    std::thread::sleep(std::time::Duration::from_millis(5));
                }
                Err(error) => panic!("waiting for the import worker: {error}"),
            }
        };
        let error = result.unwrap_err();
        assert_eq!(error.kind, "validation");
        assert_eq!(error.message, "Choose a department for overtime.");
        assert_eq!(fixture.read("crew_members"), "[]");
    }

    #[gpui_kit::test]
    fn delete_can_be_cancelled_and_confirmation_removes_only_the_open_row(cx: &mut TestAppContext) {
        let fixture = Fixture::new(SEED);
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        open(&app, cx, "CrewMember", 2);
        let before = fixture.read("crew_members");
        click(cx, "delete-record");
        assert_eq!(cx.pending_prompt().unwrap().0, "Delete Grace (ID 2)?");
        answer(&app, cx, "Cancel");
        assert_eq!(fixture.read("crew_members"), before);
        cx.update(|_, cx| {
            assert_eq!(
                app.read(cx)
                    .active_editor()
                    .unwrap()
                    .baseline
                    .as_ref()
                    .unwrap()
                    .id,
                2
            );
        });

        click(cx, "delete-record");
        answer(&app, cx, "Delete");
        assert_eq!(ids(&app, cx), [1, 3]);
        assert_eq!(fixture.read("crew_members"),
            "[[1, \"Ada\", \"Engineer\", \"Engineering\", 12], [3, \"Matz\", \"Designer\", \"Design\", 7]]");
        cx.update(|_, cx| assert!(app.read(cx).active_editor().is_none()));
    }

    #[gpui_kit::test]
    fn stale_case_change_protects_the_record_from_delete_and_update(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        fixture.sql(
            "
            DROP TABLE crew_members;
            CREATE TABLE crew_members (id INTEGER PRIMARY KEY, name TEXT COLLATE NOCASE NOT NULL,
                role TEXT NOT NULL, department TEXT NOT NULL, hours INTEGER NOT NULL);
            INSERT INTO crew_members VALUES (2, 'Grace', 'Captain', 'Operations', 2);
        ",
        );
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "CrewMember", 2);
        click(cx, "delete-record");
        fixture.sql("UPDATE crew_members SET name = 'grace' WHERE id = 2");
        answer(&app, cx, "Delete");
        let changed = "[[2, \"grace\", \"Captain\", \"Operations\", 2]]";
        assert_eq!(fixture.read("crew_members"), changed);
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(app.error && app.status.contains("changed outside"));
            assert_eq!(
                app.active_editor().unwrap().baseline.as_ref().unwrap().id,
                2
            );
        });

        edit_hours(&app, cx, "9");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(fixture.read("crew_members"), changed);
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(app.error && app.status.contains("changed outside"));
            assert_eq!(
                app.active_editor()
                    .unwrap()
                    .view
                    .read(cx)
                    .values()
                    .text("hours"),
                "9"
            );
        });
    }

    #[gpui_kit::test]
    fn empty_roster_creates_a_valid_row_and_refreshes_saved_overtime(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        click(cx, "new-record");
        click(cx, "save-record");
        assert_eq!(fixture.read("crew_members"), "[]");

        edit(cx, "name", "Katherine");
        edit(cx, "role", "Analyst");
        edit_hours(&app, cx, "45");
        edit(cx, "department", " Unassigned ");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(fixture.read("crew_members"), "[]");
        edit(cx, "department", "Operations");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(ids(&app, cx), [1]);
        assert_eq!(
            fixture.read("crew_members"),
            "[[1, \"Katherine\", \"Analyst\", \"Operations\", 45]]"
        );
        saved_overtime_text(cx, 5, "true");
    }
}
