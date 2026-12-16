// Explicit --database mode owns no tables, migrations, or seed data.
use toasty::Db;

async fn open_board(path: &str) -> toasty::Result<Db> {
    let path = std::path::Path::new(path);
    if !path.is_absolute() || !path.is_file() {
        return Err(toasty::Error::invalid_schema(
            "Expected an existing absolute roster path",
        ));
    }
    let mut db = Db::builder()
        .models(toasty::models!(crate::*))
        .build(toasty_driver_sqlite::Sqlite::open(path))
        .await?;
    let found = toasty::sql::query(
        "SELECT name FROM sqlite_schema WHERE type='table' AND name='crew_members'
         AND (SELECT count(*) FROM pragma_table_xinfo('crew_members')) = 4
         AND (SELECT count(*) FROM pragma_table_xinfo('crew_members') WHERE hidden=0 AND (
            (name='id' AND upper(type)='INTEGER' AND pk=1) OR
            (name IN ('name','role') AND upper(type)='TEXT' AND pk=0) OR
            (name='hours' AND upper(type)='INTEGER' AND pk=0))) = 4",
    )
    .exec(&mut db)
    .await?;
    if found.is_empty() {
        return Err(toasty::Error::invalid_schema(
            "Expected native crew_members(id, name, role, hours)",
        ));
    }
    Ok(db)
}

fn db(cx: &Cx) -> Db {
    topcoat::context::context::<Db>(cx).clone()
}

fn search_pattern(query: &str) -> String {
    let needle = query
        .trim()
        .replace('!', "!!")
        .replace('%', "!%")
        .replace('_', "!_");
    format!("%{needle}%")
}

async fn save_shared_member(
    db: &mut Db,
    id: i64,
    before: (String, String, String),
    after: (&str, &str, i64),
) -> toasty::Result<bool> {
    let changed = toasty::sql::statement(
        "UPDATE crew_members SET name = ?1, role = ?2, hours = ?3
         WHERE id = ?4 AND name COLLATE BINARY = ?5 AND role COLLATE BINARY = ?6
           AND CAST(hours AS TEXT) = ?7",
    )
    .bind(after.0.to_owned())
    .bind(after.1.to_owned())
    .bind(after.2)
    .bind(id)
    .bind(before.0)
    .bind(before.1)
    .bind(before.2)
    .exec(db)
    .await?;
    Ok(changed == 1)
}
