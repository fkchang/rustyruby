// Generated from the shared crew roster resource.
mod helpers {
pub fn overtime_hours(mut v_hours: i64) -> i64 {
    let mut v_extra = ((v_hours).checked_sub(40_i64)).unwrap_or_else(|| panic!("{}{}", "", "integer outside i64 range"));
    let r2r_result = if ((v_extra) > 0) {
        let r2r_result = v_extra;
        r2r_result
    } else {
        let r2r_result = 0_i64;
        r2r_result
    };
    r2r_result
}

pub fn overtime(mut v_hours: i64) -> bool {
    let r2r_result = ((overtime_hours(v_hours)) > 0);
    r2r_result
}
}

pub fn details(saved: &Values) -> RecordDetails {
    let hours = saved.text("hours").parse::<i64>().expect("saved integer field");
    vec![
        ("Overtime hours", helpers::overtime_hours(hours).to_string()),
        ("Overtime", helpers::overtime(hours).to_string()),
    ]
}
