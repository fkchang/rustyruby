async fn import_records(store: &r2r_seaorm::Store, model: &'static str, path: String, job: ImportJob) -> DbResult {
    use std::io::Read;
    const MAX_BYTES: u64 = 16 * 1024 * 1024;
    const MAX_ROWS: usize = 10_000;
    job.check()?;
    job.report(0, 0, "Reading CSV...".into());
    let file = std::fs::File::open(path).map_err(|error| DbError::new("csv", error.to_string()))?;
    let mut bytes = Vec::new();
    file.take(MAX_BYTES + 1).read_to_end(&mut bytes).map_err(|error| DbError::new("csv", error.to_string()))?;
    if bytes.len() as u64 > MAX_BYTES { return Err(DbError::new("csv", "CSV exceeds the 16 MiB import limit.")); }
    let definition = spec(model);
    let mut reader = csv::ReaderBuilder::new().from_reader(bytes.as_slice());
    let headers = reader.headers().map_err(|error| DbError::new("csv", error.to_string()))?.clone();
    if headers.is_empty() { return Err(DbError::new("csv", "CSV requires a header row.")); }
    let mut seen = std::collections::HashSet::new();
    let mut fields = Vec::new();
    for name in &headers {
        if !seen.insert(name) { return Err(DbError::new("csv", format!("Duplicate CSV column: {name}"))); }
        fields.push(definition.fields.iter().find(|field| field.key == name)
            .ok_or_else(|| DbError::new("csv", format!("Unknown or non-writable CSV column: {name}")))?);
    }
    let mut changes = Vec::new();
    for (index, row) in reader.records().enumerate() {
        job.check()?;
        if index == MAX_ROWS { return Err(DbError::new("csv", "CSV exceeds the 10,000 record import limit.")); }
        let row = row.map_err(|error| DbError::new("csv", format!("Row {}: {error}", index + 2)))?;
        let mut values = Values::defaults(definition);
        for (field, text) in fields.iter().zip(row.iter()) {
            let value = if matches!(field.kind, FieldKind::Boolean) {
                match text.trim().to_lowercase().as_str() {
                    "true" | "1" => Value::Flag(true), "false" | "0" => Value::Flag(false),
                    _ => return Err(DbError::new("csv", format!("Row {}: {} expects true/false or 1/0.", index + 2, field.label))),
                }
            } else { Value::Text(text.into()) };
            values.0.insert(field.key, value);
        }
        let errors = values.errors(definition);
        if !errors.is_empty() { return Err(DbError::new("csv", format!("Row {}: {}", index + 2, errors.values().cloned().collect::<Vec<_>>().join(" ")))); }
        changes.push(Change { model, before: None, values });
    }
    if changes.is_empty() { return Err(DbError::new("csv", "CSV has no data rows.")); }
    job.report(0, changes.len(), format!("Importing {} records...", changes.len()));
    save_records_observed(store, changes, Some(&job)).await
}
