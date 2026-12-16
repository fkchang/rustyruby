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

pub fn unassigned_overtime(mut v_hours: i64, mut v_department: &str) -> bool {
    let r2r_result = (overtime(v_hours) && ((&((v_department).trim_matches(|c: char| matches!(c, '\0' | '\t' | '\n' | '\x0b' | '\x0c' | '\r' | ' ')).to_owned())).chars().flat_map(char::to_lowercase).collect::<String>() == "unassigned".to_owned()));
    r2r_result
}
}

pub fn details(values: &Values) -> RecordDetails {
    let input_hours = values.text("hours").trim().parse::<i64>().expect("checked integer field");
    vec![
        ("Overtime hours", helpers::overtime_hours(input_hours).to_string()),
        ("Overtime", helpers::overtime(input_hours).to_string()),
    ]
}

pub fn highlights(values: &Values) -> RecordHighlights {
    let input_hours = values.text("hours").trim().parse::<i64>().expect("checked integer field");
    let mut matches = Vec::new();
    if helpers::overtime(input_hours) { matches.push(("Overtime shift", Tone::Warning)); }
    matches
}

pub fn validate_record(values: &Values) -> RecordErrors {
    let input_hours = values.text("hours").trim().parse::<i64>().expect("checked integer field");
    let input_department = values.text("department");
    let mut matches = Vec::new();
    if helpers::unassigned_overtime(input_hours, input_department) { matches.push(("department", "Choose a department for overtime.")); }
    matches
}
