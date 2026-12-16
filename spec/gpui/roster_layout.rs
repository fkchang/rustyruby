#[cfg(test)]
mod roster_layout_tests {
    use super::{support::*, EditorApp};
    use gpui_kit::test::TestWindowExt;
    use gpui_kit::{Entity, Focusable, Role, TestAppContext, VisualTestContext};

    #[gpui_kit::test]
    fn reordered_screen_controls_the_native_view_and_preserves_storage(cx: &mut TestAppContext) {
        let fixture = Fixture::new("INSERT INTO crew_members (id, name, role, department, hours) VALUES
            (1, 'Ada', 'Engineer', 'Engineering', 41), (2, 'Grace', 'Captain', 'Operations', 47),
            (3, 'Matz', 'Designer', 'Design', 39);");
        let (app, cx) = start(cx, &fixture);
        cx.simulate_accessibility_activation();
        cx.update(|window, cx| {
            let table = app.read(cx).tables["CrewMember"].clone();
            table.focus_handle(cx).focus(window, cx);
            window.render_frame(cx);
            assert_eq!(table.read(cx).delegate().definition.columns, ["hours", "department", "name"]);
            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            for name in ["Crew Assignments", "Find an assignment", "Hours", "Department", "Name"] {
                assert!(tree.contains(name), "missing accessible {name}");
            }
            assert!(!tree.contains("Sort by Role"));
            assert!(!tree.contains("Shift report"), "a screen without a report rendered report controls");
            window.press("alt-1", cx);
        });
        cx.run_until_parked();
        assert_eq!(visible_ids(&app, cx), [2, 1, 3]);
        edit(cx, "search", "Captain");
        assert!(visible_ids(&app, cx).is_empty());
        edit(cx, "search", "Ada");
        assert!(visible_ids(&app, cx).is_empty());
        edit(cx, "search", "Operations");
        assert_eq!(visible_ids(&app, cx), [2]);

        open(&app, cx, "CrewMember", 2);
        cx.update(|window, cx| {
            window.render_frame(cx);
            let shift = window.find(("form-section-heading", 0usize));
            let identity = window.find(("form-section-heading", 1usize));
            assert_eq!(shift.role(), Some(Role::Heading));
            assert_eq!(identity.role(), Some(Role::Heading));
            let order = [shift.bounds(), window.find("hours").bounds(), window.find("department").bounds(),
                identity.bounds(), window.find("role").bounds(), window.find("name").bounds()];
            assert!(order.windows(2).all(|pair| pair[0].origin.y < pair[1].origin.y));

            let tree = window.debug_a11y_tree_json().expect("active accessibility tree");
            for name in ["Shift details", "Crew identity", "Record warnings", "Overtime shift"] {
                assert!(tree.contains(name), "missing accessible {name}");
            }
            let painted = gpui_kit::base::test_support::texts(window);
            let position = |text: &str| painted.iter().find(|item| item.text() == text && item.visible())
                .unwrap_or_else(|| panic!("missing visible {text}")).bounds().origin.y;
            assert!(position("Overtime: true") < position("Overtime hours: 7"));
            assert!(position("Overtime hours: 7") < position("Overtime shift"));

            let editor = app.read(cx).active_editor().unwrap();
            assert_eq!(editor.title(cx), "Grace");
            assert!(editor.view.read(cx).inputs["hours"].focus_handle(cx).is_focused(window));
        });

        edit(cx, "department", "Engineering");
        edit(cx, "role", "Navigator");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(fixture.read("crew_members"),
            "[[1, \"Ada\", \"Engineer\", \"Engineering\", 41], [2, \"Grace\", \"Navigator\", \"Engineering\", 47], [3, \"Matz\", \"Designer\", \"Design\", 39]]");
        click(cx, "close-editor");
        open(&app, cx, "CrewMember", 2);
        cx.update(|_, cx| {
            let editor = app.read(cx).active_editor().unwrap();
            assert_eq!(editor.title(cx), "Grace");
            assert_eq!(editor.baseline.as_ref().unwrap().values.text("role"), "Navigator");
        });
    }

    fn visible_ids(app: &Entity<EditorApp>, cx: &mut VisualTestContext) -> Vec<i64> {
        cx.update(|_, cx| app.read(cx).tables["CrewMember"].read(cx).delegate().rows.iter().map(|row| row.id).collect())
    }
}
