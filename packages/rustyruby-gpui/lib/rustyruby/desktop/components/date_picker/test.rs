#[test]
fn validates_canonical_dates_and_leap_years() {
    for value in ["", "2026-12-31", "2028-02-29"] { assert_eq!(validate(&Value::Text(value.into())), None); }
    for value in ["2027-02-29", "2026-13-01", "12/31/2026", "2026-1-1", "2026-12-31 "] { assert!(validate(&Value::Text(value.into())).is_some(), "{value}"); }
    assert!(validate(&Value::Flag(true)).is_some());
}
