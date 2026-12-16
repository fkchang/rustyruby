#[cfg(test)]
mod restricted_roster_tests {
    use super::support::*;
    use gpui_kit::test::TestWindowExt;
    use gpui_kit::TestAppContext;

    #[gpui_kit::test]
    fn read_update_roster_exposes_neither_creation_nor_deletion(cx: &mut TestAppContext) {
        let fixture = Fixture::new("");
        let (app, cx) = start(cx, &fixture);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("no-records-empty").is_some());
            assert!(window.try_find("new-record").is_none());
            assert!(window.try_find("import-csv").is_none());
            assert!(super::action_spec("new_record").is_none());
            assert!(super::action_spec("delete_record").is_none());
            app.update(cx, |app, cx| {
                app.dispatch_action("new_record", None, window, cx);
                assert!(app.editors.is_empty());
            });
        });

        fixture.sql(
            "INSERT INTO crew_members(id, name, role, department, hours, shift_lead)
            VALUES (2, 'Grace', 'Captain', 'Operations', 2, 'Ada');",
        );
        click(cx, "refresh-list");
        settle(&app, cx);
        open(&app, cx, "CrewMember", 2);
        cx.update(|window, cx| {
            window.render_frame(cx);
            assert!(window.try_find("delete-record").is_none());
            assert!(window.try_find("save-record").is_some());
        });
        edit(cx, "shift_lead", "Matz");
        click(cx, "save-record");
        settle(&app, cx);
        assert_eq!(
            fixture.read("crew_members"),
            "[[2, \"Grace\", \"Captain\", \"Operations\", 2, \"Matz\"]]"
        );
    }
}
