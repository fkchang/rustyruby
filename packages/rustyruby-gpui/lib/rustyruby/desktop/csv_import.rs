fn read_import(
    model: &'static str,
    path: &str,
    job: &ImportJob,
    references: Option<&std::collections::HashSet<(&'static str, i64)>>,
) -> Result<ImportReview, DbError> {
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
    let mut review = ImportReview::new(model);
    for (index, row) in reader.records().enumerate() {
        job.check()?;
        if index == MAX_ROWS { return Err(DbError::new("csv", "CSV exceeds the 10,000 record import limit.")); }
        review.row_count += 1;
        let row = match row { Ok(row) => row, Err(error) => { review.issue(format!("Row {}: {error}", index + 2)); continue; } };
        let mut values = Values::defaults(definition);
        for (field, text) in fields.iter().zip(row.iter()) {
            let value = if matches!(field.kind, FieldKind::Boolean) {
                match text.trim().to_lowercase().as_str() {
                    "true" | "1" => Value::Flag(true), "false" | "0" => Value::Flag(false),
                    _ => { review.issue(format!("Row {}: {} expects true/false or 1/0.", index + 2, field.label)); Value::Flag(false) },
                }
            } else { Value::Text(text.into()) };
            values.0.insert(field.key, value);
        }
        for error in values.errors(definition).values() { review.issue(format!("Row {}: {error}", index + 2)); }
        if let Some(references) = references {
            for field in definition.fields {
                if let FieldKind::Reference(target) = field.kind {
                    let id = values.text(field.key).parse::<i64>();
                    if id.is_ok_and(|id| id > 0 && !references.contains(&(target, id))) {
                        review.issue(format!("Row {}: {} does not identify an existing {}.", index + 2, field.label, target));
                    }
                }
            }
        }
        review.changes.push(Change { model, before: None, values });
    }
    if review.row_count == 0 { review.issue("CSV has no data rows.".into()); }
    Ok(review)
}

async fn review_import(store: &r2r_seaorm::Store, model: &'static str, path: String, job: ImportJob) -> Result<ImportReview, DbError> {
    job.check()?;
    let references = if spec(model).fields.iter().any(|field| matches!(field.kind, FieldKind::Reference(_))) {
        Some(list_records(store).await?.into_iter().map(|record| (record.model, record.id)).collect())
    } else { None };
    read_import(model, &path, &job, references.as_ref())
}

async fn import_records(store: &r2r_seaorm::Store, model: &'static str, path: String, job: ImportJob) -> DbResult {
    let review = read_import(model, &path, &job, None)?;
    if !review.valid() { return Err(DbError::new("csv", review.validation_message())); }
    import_snapshot(store, review.changes, job).await
}
