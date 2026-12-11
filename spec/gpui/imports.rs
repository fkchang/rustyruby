#[cfg(test)]
mod import_tests {
    use super::{support::*, Database, Command, ImportJob, Activity, DbResult};
    use std::sync::{Arc, atomic::{AtomicBool, Ordering}};

    const SEED: &str = "INSERT INTO projects(name,description) VALUES ('Alpha','First');";

    fn import(fixture: &Fixture, csv: &str, cancel_at: Option<usize>) -> (DbResult, Vec<Activity>) {
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, csv).unwrap();
        let cancelled = Arc::new(AtomicBool::new(false));
        let (progress, updates) = async_channel::bounded(1);
        let flag = cancelled.clone();
        let collector = std::thread::spawn(move || {
            let mut seen = Vec::new();
            while let Ok(activity) = updates.recv_blocking() {
                let activity: Activity = activity;
                if cancel_at.is_some_and(|at| activity.current >= at) { flag.store(true, Ordering::SeqCst); }
                seen.push(activity);
            }
            seen
        });
        let database = Database::start(fixture.path()).unwrap();
        let response = database.send(Command::Import { model: "Task", path: path.to_str().unwrap().into(), job: ImportJob { cancelled, progress } }).unwrap();
        let result = response.recv_blocking().unwrap();
        (result, collector.join().unwrap())
    }

    #[test]
    fn csv_quotes_unicode_defaults_and_dates_round_trip() {
        let fixture = Fixture::new(SEED);
        let (result, progress) = import(&fixture, "project_id,title,notes,due_on\n1,Café,\"First line\nSecond, line\",2028-02-29\n", None);
        let records = result.unwrap();
        assert_eq!(records.len(), 1);
        assert_eq!(records[0].values.text("notes"), "First line\nSecond, line");
        assert_eq!(records[0].values.text("priority"), "1");
        assert_eq!(records[0].values.text("due_on"), "2028-02-29");
        assert!(fixture.read("tasks").contains("2028-02-29"));
        assert!(progress.iter().any(|item| item.current == 1 && item.total == 1));
    }

    #[test]
    fn invalid_second_date_writes_nothing() {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let (result, _) = import(&fixture, "project_id,title,due_on\n1,First,2028-02-29\n1,Second,2027-02-29\n", None);
        assert_eq!(result.err().unwrap().kind, "csv");
        assert_eq!(fixture.read("tasks"), before);
    }

    #[test]
    fn failed_second_insert_rolls_back_first() {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let (result, progress) = import(&fixture, "project_id,title\n1,First\n999,Missing project\n", None);
        assert!(result.is_err());
        assert!(progress.iter().any(|item| item.current == 1));
        assert_eq!(fixture.read("tasks"), before);
    }

    #[test]
    fn cancellation_after_writes_rolls_back_every_row() {
        let fixture = Fixture::new(SEED);
        let before = fixture.read("tasks");
        let mut csv = String::from("project_id,title\n");
        for n in 0..100 { csv.push_str(&format!("1,Task {n}\n")); }
        let (result, progress) = import(&fixture, &csv, Some(2));
        assert_eq!(result.err().unwrap().kind, "cancelled");
        assert!(progress.iter().any(|item| item.current >= 2));
        assert_eq!(fixture.read("tasks"), before);
    }

    #[gpui_kit::test]
    fn import_keeps_unsaved_editor_values(cx: &mut gpui_kit::TestAppContext) {
        let fixture = Fixture::new(SEED);
        let path = fixture.0.join("import.csv");
        std::fs::write(&path, "project_id,title,due_on\n1,Imported,2026-12-31\n").unwrap();
        let (app, cx) = start(cx, &fixture);
        open(&app, cx, "Project", 1);
        edit(cx, "name", "Unsaved project");
        click(cx, "import-csv");
        assert!(cx.did_prompt_for_paths());
        cx.simulate_path_prompt_response(|options| {
            assert!(options.files); assert!(!options.directories); assert!(!options.multiple);
            None
        });
        cx.run_until_parked();
        cx.update(|_, cx| assert!(!app.read(cx).picking_file));
        click(cx, "import-csv");
        cx.simulate_path_prompt_response(|_| Some(vec![path.clone()]));
        cx.run_until_parked();
        settle(&app, cx);
        cx.update(|_, cx| {
            let app = app.read(cx);
            assert!(!app.error, "{}", app.status);
            assert_eq!(app.activity.percent(), 100.0);
            assert!(!app.activity.running);
            assert_eq!(app.active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
            assert!(app.records.iter().any(|row| row.model == "Task" && row.values.text("title") == "Imported"));
        });
        assert!(!fixture.read("projects").contains("Unsaved project"));
        let before = fixture.read("tasks");
        std::fs::write(&path, "project_id,title\n1,First\n999,Second\n").unwrap();
        cx.update(|window, cx| app.update(cx, |app, cx| app.start_import(path.to_str().unwrap().into(), window, cx)));
        settle(&app, cx);
        cx.update(|_, cx| {
            assert!(app.read(cx).error);
            assert_eq!(app.read(cx).active_editor().unwrap().view.read(cx).values().text("name"), "Unsaved project");
        });
        assert_eq!(fixture.read("tasks"), before);
    }
}
