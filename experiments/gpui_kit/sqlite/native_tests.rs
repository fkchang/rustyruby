#[cfg(test)]
mod database_form_tests {
    use super::{DbClient, DbCommand, FormRecord, ProfileForm, FIXTURE};
    use gpui_kit::{Entity, TestAppContext, VisualTestContext};
    use gpui_kit::test::TestWindowExt;
    use std::process::Command;
    use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

    struct Fixture(std::path::PathBuf);
    impl Fixture {
        fn new() -> Self {
            let dir = std::env::temp_dir().join(format!("gpui-profile-{}-{}", std::process::id(), SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos()));
            std::fs::create_dir(&dir).unwrap();
            let fixture = Self(dir);
            assert!(Command::new("python3").args([FIXTURE, "init", &fixture.path()]).status().unwrap().success());
            fixture
        }
        fn path(&self) -> String { self.0.join("profiles.sqlite").to_str().unwrap().to_string() }
        fn rows(&self) -> String { self.inspect("read") }
        fn inspect(&self, command: &str) -> String {
            let output = Command::new("python3").args([FIXTURE, command, &self.path()]).output().unwrap();
            assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
            String::from_utf8(output.stdout).unwrap().trim().into()
        }
    }
    impl Drop for Fixture {
        fn drop(&mut self) { std::fs::remove_dir_all(&self.0).unwrap(); }
    }

    fn settle(form: &Entity<ProfileForm>, cx: &mut VisualTestContext) {
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            cx.run_until_parked();
            if cx.update(|_, cx| !form.read(cx).busy) { break; }
            assert!(Instant::now() < deadline, "database reply timed out");
            std::thread::sleep(Duration::from_millis(5));
        }
        cx.update(|window, cx| window.render_frame(cx));
    }

    fn edit(cx: &mut VisualTestContext, id: &'static str, value: &str) {
        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click(id, cx);
            window.press("cmd-a", cx);
            window.input(value, cx);
        });
        cx.run_until_parked();
    }

    fn tab(form: &Entity<ProfileForm>, cx: &mut VisualTestContext, index: usize) {
        cx.update(|window, cx| {
            form.update(cx, |form, cx| { form.active = index; cx.notify(); });
            window.render_frame(cx);
        });
    }

    #[gpui_kit::test]
    fn second_save_rolls_back_both_rows_keeps_edits_and_retry_commits(cx: &mut TestAppContext) {
        // This integration test intentionally includes a real database thread and I/O.
        cx.executor().allow_parking();
        let fixture = Fixture::new();
        let original = fixture.rows();
        cx.update(gpui_kit::init);
        let (form, cx) = cx.add_window_view(|window, cx| ProfileForm::new(fixture.path(), window, cx));
        settle(&form, cx);
        cx.update(|_, cx| {
            let values = form.read(cx).values(cx);
            assert_eq!(values[0].values.name, "Forrest Work");
            assert_eq!(values[1].values.name, "Forrest Personal");
            assert!(!form.read(cx).dirty(cx));
        });
        edit(cx, "name", "Work edited");
        edit(cx, "email", " SHARED@example.test ");
        tab(&form, cx, 1);
        edit(cx, "name", "Personal edited");
        edit(cx, "email", "shared@example.test");
        cx.update(|window, cx| window.click("notifications", cx));
        let drafts = cx.update(|_, cx| form.read(cx).values(cx));
        assert_eq!(fixture.rows(), original, "editing must not persist anything");

        cx.update(|window, cx| {
            window.click("submit", cx);
            assert!(form.read(cx).busy);
            assert!(form.read(cx).children.iter().all(|child| !child.read(cx).editing));
            // A second route to the same command is guarded while pending.
            form.update(cx, |form, cx| form.submit(window, cx));
        });
        settle(&form, cx);
        cx.update(|_, cx| {
            let form = form.read(cx);
            let error = form.error.as_ref().expect("second save must fail");
            assert_eq!(error.record_id, Some(2));
            assert_eq!(error.kind, "constraint");
            assert_eq!(error.writes_before_failure, 1, "first UPDATE actually completed before second failed");
            assert!(error.rolled_back);
            assert_eq!(form.values(cx), drafts, "even unnormalized email edits survive failure");
            assert_eq!(form.baseline[0].values.email, "work@example.test");
            assert_eq!(form.baseline[1].values.email, "personal@example.test");
            assert!(form.dirty(cx));
            assert!(form.children.iter().all(|child| child.read(cx).editing));
        });
        assert_eq!(fixture.rows(), original, "independent SQLite connection must see rollback of BOTH rows");
        assert_eq!(fixture.inspect("audit"), "[]", "transactional trigger effects must roll back too");

        edit(cx, "email", " PERSONAL.NEW@example.test ");
        cx.update(|window, cx| {
            window.click("submit", cx);
            form.update(cx, |form, cx| form.submit(window, cx));
        });
        settle(&form, cx);
        cx.update(|_, cx| {
            let form = form.read(cx);
            assert!(form.error.is_none());
            assert!(!form.dirty(cx));
            assert_eq!(form.values(cx)[0].values.email, "shared@example.test");
            assert_eq!(form.values(cx)[1].values.email, "personal.new@example.test");
        });
        assert_eq!(fixture.rows(), r#"[[1, "Work edited", "shared@example.test", 1], [2, "Personal edited", "personal.new@example.test", 1]]"#);
        assert_eq!(fixture.inspect("audit"), "[[1], [2]]", "one committed update per record, despite double submit");
    }

    #[gpui_kit::test]
    fn missing_database_is_recoverable_and_does_not_create_a_file(cx: &mut TestAppContext) {
        cx.executor().allow_parking();
        let fixture = Fixture::new();
        let missing = fixture.0.join("missing.sqlite");
        cx.update(gpui_kit::init);
        let (form, cx) = cx.add_window_view(|window, cx| ProfileForm::new(missing.to_str().unwrap().into(), window, cx));
        settle(&form, cx);
        cx.update(|_, cx| {
            assert!(form.read(cx).error.is_some());
            assert!(form.read(cx).baseline.is_empty());
            assert!(!form.read(cx).dirty(cx));
            assert!(form.read(cx).children.iter().all(|child| !child.read(cx).editing));
        });
        assert!(!missing.exists());
    }

    #[test]
    fn first_save_failure_does_not_write_later_records() {
        let fixture = Fixture::new();
        let original = fixture.rows();
        let client = DbClient::start(fixture.path()).unwrap();
        let mut drafts: Vec<FormRecord> = client.request(DbCommand::Load(vec![1, 2])).unwrap().recv_blocking().unwrap().unwrap();
        drafts[0].values.email = "personal@example.test".into();
        drafts[1].values.name = "Must not persist".into();
        let failure = client.request(DbCommand::Save(drafts)).unwrap().recv_blocking().unwrap().unwrap_err();
        assert_eq!(failure.record_id, Some(1));
        assert_eq!(failure.writes_before_failure, 0);
        assert!(failure.rolled_back);
        assert_eq!(fixture.rows(), original);
    }
}
