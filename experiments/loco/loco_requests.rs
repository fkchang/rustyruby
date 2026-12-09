// Copied into the scaffold as a test driver. The verifier substitutes APP_CRATE.
use axum::{
    body::{to_bytes, Body},
    http::Request,
    Router,
};
use loco_rs::{app::Hooks, boot::StartMode, environment::Environment};
use sea_orm::{EntityTrait, PaginatorTrait};
use serde_json::{json, Value};
use tower::ServiceExt;
use APP_CRATE::{app::App, models::_entities::posts};

async fn request(app: &Router, method: &str, path: &str, payload: Option<Value>) -> (u16, Value) {
    let body = payload.map_or_else(Body::empty, |json| Body::from(json.to_string()));
    let req = Request::builder()
        .method(method)
        .uri(path)
        .header("content-type", "application/json")
        .body(body)
        .unwrap();
    let response = app.clone().oneshot(req).await.unwrap();
    let status = response.status().as_u16();
    let bytes = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
    let json = serde_json::from_slice(&bytes).unwrap_or_else(|_| {
        panic!(
            "{method} {path}: {status} {}",
            String::from_utf8_lossy(&bytes)
        )
    });
    (status, json)
}

#[tokio::main]
async fn main() {
    let validated = std::env::args().any(|a| a == "--validated");
    let config = App::load_config(&Environment::Test).await.unwrap();
    let boot = App::boot(StartMode::ServerOnly, &Environment::Test, config)
        .await
        .unwrap();
    let app = boot.router.unwrap();
    let db = &boot.app_context.db;
    let before = posts::Entity::find().count(db).await.unwrap();

    let (create_status, created) = request(
        &app,
        "POST",
        "/api/posts",
        Some(json!({"title": "First post"})),
    )
    .await;
    assert_eq!(create_status, 201, "{created}");
    let id = created["id"].as_i64().unwrap();
    let stored = posts::Entity::find_by_id(id)
        .one(db)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(stored.title.as_deref(), Some("First post"));
    let (show_status, shown) = request(&app, "GET", &format!("/api/posts/{id}"), None).await;
    assert_eq!(show_status, 200);
    assert_eq!(created, shown);
    let (missing_status, missing_body) = request(&app, "GET", "/api/posts/999999999", None).await;
    assert_eq!(missing_status, 404);

    let mut blank_statuses = Vec::new();
    for title in ["", "  "] {
        let (status, body) =
            request(&app, "POST", "/api/posts", Some(json!({"title": title}))).await;
        if validated {
            assert_eq!(status, 422, "{body}");
            assert_eq!(body["errors"]["title"][0], "can't be blank");
        } else {
            assert_eq!(status, 201, "{body}");
            let id = body["id"].as_i64().unwrap();
            let stored = posts::Entity::find_by_id(id)
                .one(db)
                .await
                .unwrap()
                .unwrap();
            assert_eq!(stored.title.as_deref(), Some(title));
        }
        blank_statuses.push(status);
    }
    let count = posts::Entity::find().count(db).await.unwrap();
    assert_eq!(count - before, if validated { 1 } else { 3 });
    println!(
        "R2R_LOCO_RESULT={}",
        json!({
            "create_status": create_status, "show_status": show_status, "title": shown["title"],
            "missing_status": missing_status, "missing_body": missing_body, "fields": shown.as_object().unwrap().keys().collect::<Vec<_>>(),
            "persisted_delta": count - before, "blank_statuses": blank_statuses
        })
    );
}
