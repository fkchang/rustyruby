#[test]
fn progress_is_bounded_and_handles_unknown_total() {
    assert_eq!(Activity::default().percent(), 0.);
    let mut activity = Activity { current: 1, total: 4, ..Default::default() };
    assert_eq!(activity.percent(), 25.);
    activity.current = 9;
    assert_eq!(activity.percent(), 100.);
}
