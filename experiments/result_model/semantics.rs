use std::io;
use std::num::ParseIntError;

fn read_text(fail: bool, events: &mut Vec<&'static str>) -> Result<String, io::Error> {
    events.push("read");
    if fail {
        Err(io::Error::new(io::ErrorKind::PermissionDenied, "access denied"))
    } else {
        Ok("42".to_owned())
    }
}

fn load_text(fail: bool, events: &mut Vec<&'static str>) -> Result<String, io::Error> {
    events.push("before");
    let text = read_text(fail, events)?;
    events.push("after");
    Ok(text)
}

#[derive(Debug)]
enum AppError {
    Io(io::Error),
    Parse(ParseIntError),
}

fn parse_text(text: &str) -> Result<i64, AppError> {
    let value = text.parse::<i64>().map_err(AppError::Parse)?;
    Ok(value)
}

fn load_number(fail: bool, events: &mut Vec<&'static str>) -> Result<i64, AppError> {
    let text = read_text(fail, events).map_err(AppError::Io)?;
    parse_text(&text)
}

#[test]
fn success_propagates_a_value_once() {
    let mut events = Vec::new();
    assert_eq!(load_text(false, &mut events).unwrap(), "42");
    assert_eq!(events, ["before", "read", "after"]);
}

#[test]
fn propagation_preserves_native_error_and_prior_effects() {
    let mut events = Vec::new();
    let error = load_text(true, &mut events).unwrap_err();
    assert_eq!(error.kind(), io::ErrorKind::PermissionDenied);
    assert_eq!(error.to_string(), "access denied");
    assert_eq!(events, ["before", "read"]);
}

#[test]
fn an_err_is_an_ordinary_value() {
    let mut events = Vec::new();
    let result = read_text(true, &mut events);
    events.push("continued");
    assert!(result.is_err());
    assert_eq!(events, ["read", "continued"]);
}

#[test]
fn matching_handles_an_error_without_unwinding() {
    let mut events = Vec::new();
    let result = load_text(true, &mut events);
    let value = match result {
        Ok(value) => value,
        Err(error) => {
            assert_eq!(error.kind(), io::ErrorKind::PermissionDenied);
            "fallback".to_owned()
        }
    };
    events.push("handled");
    assert_eq!(value, "fallback");
    assert_eq!(events, ["before", "read", "handled"]);
}

#[test]
fn error_adaptation_preserves_concrete_payloads() {
    let error = load_number(true, &mut Vec::new()).unwrap_err();
    match error {
        AppError::Io(native) => assert_eq!(native.kind(), io::ErrorKind::PermissionDenied),
        AppError::Parse(_) => panic!("wrong error variant"),
    }
    match parse_text("wrong").unwrap_err() {
        AppError::Parse(native) => assert_eq!(native.kind(), &std::num::IntErrorKind::InvalidDigit),
        AppError::Io(_) => panic!("wrong error variant"),
    }
}

#[test]
fn checked_arithmetic_stays_optional_until_explicitly_adapted() {
    let absent = 1_i64.checked_div(0);
    assert_eq!(absent, None);
    let adapted: Result<i64, &str> = absent.ok_or("invalid division");
    assert_eq!(adapted, Err("invalid division"));
}
