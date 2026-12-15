use toasty::{
    Db,
    migration::{MigrationFile, MigrationSet},
};

// Toasty skips applied IDs. Check the stored names first so a changed declaration
// cannot silently reuse an ID or apply a migration to a different app's database.
async fn check_history(db: &mut Db) -> toasty::Result<()> {
    let history = toasty::sql::query(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='__toasty_migrations'",
    )
    .exec(db)
    .await?;
    if history.is_empty() {
        return Ok(());
    }
    let mut expected = Vec::new();
    for migration in MIGRATIONS.migrations() {
        let name = migration.name();
        expected.push(format!("(id={} AND name='{}')", migration.id(), name));
        // The first task board predates generated migrations. Its schema is compatible
        // only with this exact initial model and seed list.
        if name == "1_72d3cbada4403661" {
            expected.push("(id=1 AND name='001_tasks.sql')".to_string());
        }
    }
    let sql = format!(
        "SELECT name FROM __toasty_migrations WHERE NOT ({})",
        expected.join(" OR ")
    );
    if !toasty::sql::query(sql).exec(db).await?.is_empty() {
        return Err(toasty::Error::invalid_schema(
            "Migration history differs. Check TOPCOAT_DB or use a new migration version.",
        ));
    }
    Ok(())
}

async fn open_board(path: &str) -> toasty::Result<Db> {
    let mut db = Db::builder()
        .models(toasty::models!(crate::*))
        .connect(&format!("sqlite:{path}"))
        .await?;
    check_history(&mut db).await?;
    MIGRATIONS.apply(&db).await?;
    Ok(db)
}

fn db(cx: &Cx) -> Db {
    topcoat::context::context::<Db>(cx).clone()
}

fn search_pattern(query: &str) -> String {
    let needle = query
        .trim()
        .to_lowercase()
        .replace('!', "!!")
        .replace('%', "!%")
        .replace('_', "!_");
    format!("%{needle}%")
}

// Count and fetch against the same SQLite snapshot. Only the page needs relations
// and ordering. The requested number can come from a stale or edited browser signal.
// Keep Toasty's model-specific query type until its association paths are bound.
macro_rules! fetch_page {
    ($db:expr, $filter:expr, |$rows:ident| $ordered:expr, $requested:expr, $size:expr $(,)?) => {{
        let store = $db;
        let mut tx = store.transaction().await?;
        let $rows = $filter;
        let total = $rows.clone().count().exec(&mut tx).await?;
        let pages = (total as usize).div_ceil($size).max(1);
        let current = ($requested).clamp(1, pages);
        let records = ($ordered)
            .limit($size)
            .offset((current - 1) * $size)
            .exec(&mut tx)
            .await?;
        tx.commit().await?;
        (records, current, pages)
    }};
}
