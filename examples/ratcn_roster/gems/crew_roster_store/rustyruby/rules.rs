// Generated from the shared Crew Roster resource.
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
fn validate_values(values: &[Value]) -> Result<(), String> {
    {
        let Some(Value::Integer(hours)) = values.get(3) else { return Err("Invalid roster values".into()); };
        if *hours < 0 { return Err("Invalid roster values".into()); }
        let Some(Value::Text(department)) = values.get(2) else { return Err("Invalid roster values".into()); };
        if unassigned_overtime(*hours, department.as_str()) { return Err("Choose a department for overtime.".into()); }
    }
    Ok(())
}
