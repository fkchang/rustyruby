// Explicit --database mode owns no tables, migrations, or seed data.
use toasty::Db;

async fn open_board(path: &str) -> toasty::Result<Db> {
    let path = std::path::Path::new(path);
    if !path.is_absolute() || !path.is_file() {
        return Err(toasty::Error::invalid_schema(
            "Expected an existing absolute resource database path",
        ));
    }
    let mut db = Db::builder()
        .models(toasty::models!(crate::*))
        .build(toasty_driver_sqlite::Sqlite::open(path))
        .await?;
    let found = toasty::sql::query(ROSTER_SCHEMA).exec(&mut db).await?;
    if found.is_empty() {
        return Err(toasty::Error::invalid_schema(EXPECTED_ROSTER));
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

async fn save_shared_member<const N: usize>(
    db: &mut Db,
    id: i64,
    before: [String; N],
    after: [toasty::stmt::Value; N],
) -> toasty::Result<bool> {
    let mut update = toasty::sql::statement(ROSTER_UPDATE);
    for value in after {
        update = update.bind(value);
    }
    update = update.bind(id);
    for original in before {
        update = update.bind(original);
    }
    Ok(update.exec(db).await? == 1)
}
