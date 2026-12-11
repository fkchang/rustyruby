#[cfg(test)]
mod support {
    use super::{EditorApp, FIXTURE, SCHEMA_SQL};
    use gpui_kit::{AppContext, Entity, TestAppContext, VisualTestContext};
    use gpui_kit::test::TestWindowExt;
    use std::{process::Command, time::{Duration, Instant, SystemTime, UNIX_EPOCH}, sync::atomic::{AtomicU64, Ordering}};
    static SERIAL: AtomicU64 = AtomicU64::new(0);

    pub struct Fixture(pub std::path::PathBuf);
    impl Fixture {
        pub fn new(seed: &str) -> Self {
            let path = std::env::temp_dir().join(format!("editors-{}-{}-{}", std::process::id(), SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos(), SERIAL.fetch_add(1, Ordering::Relaxed)));
            std::fs::create_dir(&path).unwrap();
            let fixture = Self(path);
            fixture.command("init", &[SCHEMA_SQL]);
            if !seed.is_empty() { fixture.command("sql", &[seed]); }
            fixture
        }
        pub fn path(&self) -> String { self.0.join("records.sqlite").to_str().unwrap().into() }
        pub fn command(&self, command: &str, args: &[&str]) -> String {
            let output = Command::new("python3").args([FIXTURE, command, &self.path()]).args(args).output().unwrap();
            assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
            String::from_utf8(output.stdout).unwrap().trim().into()
        }
        pub fn read(&self, table: &str) -> String { self.command("read", &[table]) }
        pub fn sql(&self, sql: &str) {
            assert!(Command::new("python3").args(["-c", "import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.executescript(sys.argv[2]); c.commit()", &self.path(), sql]).status().unwrap().success());
        }
    }
    impl Drop for Fixture { fn drop(&mut self) { std::fs::remove_dir_all(&self.0).unwrap(); } }

    pub fn start<'a>(cx: &'a mut TestAppContext, fixture: &Fixture) -> (Entity<EditorApp>, &'a mut VisualTestContext) {
        cx.executor().allow_parking();
        cx.update(gpui_kit::init);
        cx.update(super::configure_editor);
        let mut app = None;
        let (_, cx) = cx.add_window_view(|window, cx| {
            let editor = cx.new(|cx| EditorApp::new(fixture.path(), window, cx));
            app = Some(editor.clone());
            gpui_kit::base::Root::new(editor, window, cx)
        });
        let app = app.unwrap();
        settle(&app, cx);
        (app, cx)
    }

    pub fn settle(app: &Entity<EditorApp>, cx: &mut VisualTestContext) {
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            cx.run_until_parked();
            if cx.update(|_, cx| !app.read(cx).busy) { break; }
            assert!(Instant::now() < deadline, "database worker timed out");
            std::thread::sleep(Duration::from_millis(5));
        }
        cx.update(|window, cx| window.render_frame(cx));
    }

    pub fn edit(cx: &mut VisualTestContext, field: &'static str, value: &str) {
        cx.update(|window, cx| {
            window.render_frame(cx); window.click(field, cx);
            window.press("cmd-a", cx); window.input(value, cx);
        });
        cx.run_until_parked();
    }

    pub fn click(cx: &mut VisualTestContext, field: &'static str) {
        cx.update(|window, cx| { window.render_frame(cx); window.click(field, cx); });
        cx.run_until_parked();
    }

    pub fn open(app: &Entity<EditorApp>, cx: &mut VisualTestContext, model: &'static str, id: i64) {
        cx.update(|window, cx| app.update(cx, |app, cx| app.open_record(model, id, window, cx)));
        cx.run_until_parked();
    }

    pub fn answer(app: &Entity<EditorApp>, cx: &mut VisualTestContext, label: &str) {
        assert!(cx.has_pending_prompt());
        cx.simulate_prompt_answer(label);
        settle(app, cx);
    }
}
