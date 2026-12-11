#[cfg(test)]
mod spike_tests {
    use super::{LatestRows, Model_profile, View_directory, View_profile, Workspace};
    use gpui_kit::TestAppContext;
    use gpui_kit::test::TestWindowExt;

    #[test]
    fn action_guard_protects_every_caller_and_instances_are_independent() {
        let mut work = Model_profile::new();
        let personal = Model_profile::new();
        assert!(!work.action_save());
        work.s_name.clear();
        assert!(!work.action_save());
        assert_eq!(work.s_saved_name, "Forrest");
        work.s_name = "Work name".into();
        assert!(work.action_save());
        assert_eq!(work.s_saved_name, "Work name");
        assert_eq!(personal.s_saved_name, "Forrest");
        work.s_name = "Unsaved".into();
        work.action_reset();
        assert_eq!(work.s_name, "Work name");
    }

    #[test]
    fn latest_result_wins_even_when_old_worker_finishes_last() {
        let mut resource = LatestRows::default();
        let old = resource.begin("A".into()).unwrap();
        let new = resource.begin("G".into()).unwrap();
        assert!(resource.finish(new, vec!["Grace".into()]));
        assert!(!resource.finish(old, vec!["Ada".into()]));
        assert_eq!(resource.value, ["Grace"]);
        assert!(!resource.loading);
        assert_eq!(resource.begin("G".into()), None);
        let next = resource.begin("none".into()).unwrap();
        assert!(resource.finish(next, vec![]));
        assert!(resource.value.is_empty());
    }

    #[gpui_kit::test]
    fn native_input_checkbox_save_and_reset(cx: &mut TestAppContext) {
        cx.update(gpui_kit::init);
        cx.update(super::bind_shortcuts);
        let (view, cx) = cx.add_window_view(View_profile::new);
        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click("name", cx);
            window.press("cmd-a", cx);
            window.input("Ada", cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            assert_eq!(view.read(cx).model.s_name, "Ada");
            let input_id = view.read(cx).input_name.entity_id();
            window.click("notifications", cx);
            assert!(!view.read(cx).model.s_notifications);
            assert_eq!(view.read(cx).input_name.entity_id(), input_id);
            assert_eq!(view.read(cx).input_name.read(cx).selected_range(), 3..3);
            window.press("cmd-s", cx);
            assert_eq!(view.read(cx).model.s_saved_name, "Ada");
            assert!(!view.read(cx).model.can_save());
            window.click("name", cx);
            window.press("cmd-a", cx);
            window.input("Draft", cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            window.click("reset", cx);
            assert_eq!(view.read(cx).model.s_name, "Ada");
            assert_eq!(view.read(cx).input_name.read(cx).value().as_ref(), "Ada");
        });
    }

    #[gpui_kit::test]
    fn tabs_retain_independent_components_and_close_releases_owner(cx: &mut TestAppContext) {
        cx.update(gpui_kit::init);
        let (workspace, cx) = cx.add_window_view(Workspace::new);
        let work = cx.update(|_, cx| workspace.read(cx).tab_0.as_ref().unwrap().downgrade());
        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click("name", cx);
            window.press("cmd-a", cx);
            window.input("Office", cx);
        });
        cx.run_until_parked();
        cx.update(|window, cx| {
            assert_eq!(workspace.read(cx).tab_0.as_ref().unwrap().read(cx).model.s_name, "Office");
            assert_eq!(workspace.read(cx).tab_1.as_ref().unwrap().read(cx).model.s_name, "Forrest");
            workspace.update(cx, |workspace, cx| { workspace.tab_0 = None; cx.notify(); });
        });
        cx.run_until_parked();
        cx.update(|_, cx| assert!(work.upgrade().is_none()));
    }

    #[gpui_kit::test]
    fn closing_resource_owner_drops_pending_task(cx: &mut TestAppContext) {
        cx.update(gpui_kit::init);
        let (workspace, cx) = cx.add_window_view(Workspace::new);
        let directory = cx.update(|_, cx| {
            let directory = workspace.read(cx).tab_2.as_ref().unwrap();
            assert!(directory.read(cx).resource_matches.loading);
            assert!(directory.read(cx).task_matches.is_some());
            directory.downgrade()
        });
        workspace.update(cx, |workspace, cx| { workspace.active = 2; cx.notify(); });
        cx.update(|window, cx| {
            window.render_frame(cx);
            workspace.update(cx, |workspace, cx| { workspace.tab_2 = None; cx.notify(); });
        });
        cx.run_until_parked();
        cx.update(|_, _| assert!(directory.upgrade().is_none()));
    }

    #[gpui_kit::test]
    fn native_search_selection_and_empty_results(cx: &mut TestAppContext) {
        cx.update(gpui_kit::init);
        let (view, cx) = cx.add_window_view(View_directory::new);
        cx.update(|window, cx| {
            window.render_frame(cx);
            window.click("query", cx);
            window.input("G", cx);
        });
        cx.run_until_parked();
        cx.executor().advance_clock(std::time::Duration::from_millis(200));
        cx.run_until_parked();
        cx.update(|window, cx| {
            assert_eq!(view.read(cx).resource_matches.value, ["Grace Hopper"]);
            window.render_frame(cx);
            window.click("select", cx);
            window.click("open", cx);
            assert_eq!(view.read(cx).model.s_opened, "Grace Hopper");
            window.click("query", cx);
            window.press("cmd-a", cx);
            window.input("Nobody", cx);
        });
        cx.run_until_parked();
        cx.executor().advance_clock(std::time::Duration::from_millis(200));
        cx.run_until_parked();
        cx.update(|_, cx| {
            assert!(view.read(cx).resource_matches.value.is_empty());
            assert_eq!(view.read(cx).model.s_selected, "");
            assert!(!view.read(cx).model.can_open());
        });
    }
}
