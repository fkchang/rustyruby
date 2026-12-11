async fn import_records(_: &r2r_seaorm::Store, _: &'static str, _: String, _: ImportJob) -> DbResult {
    Err(DbError::new("unsupported", "No CSV import is configured for this application."))
}
