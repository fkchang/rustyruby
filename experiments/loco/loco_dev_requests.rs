// Socket-free transport for the live-reload spec. Uses Loco's development
// boot path and its real HTTP router; only the request transport is replaced.
use axum::{
    body::{to_bytes, Body},
    http::Request,
};
use loco_rs::{app::Hooks, boot::StartMode, environment::Environment};
use posts_reference::app::App;
use serde_json::{json, Value};
use std::{
    env,
    fs::{self, OpenOptions},
    io::{BufRead, BufReader, Write},
};
use tower::ServiceExt;

#[tokio::main]
async fn main() {
    let env = Environment::Development;
    let config = App::load_config(&env).await.unwrap();
    let router = App::boot(StartMode::ServerOnly, &env, config)
        .await
        .unwrap()
        .router
        .unwrap();
    let open_pipe = |name| {
        OpenOptions::new()
            .read(true)
            .write(true)
            .open(env::var(name).unwrap())
            .unwrap()
    };
    let requests = open_pipe("R2R_REQUEST_FIFO");
    let mut responses = open_pipe("R2R_RESPONSE_FIFO");
    fs::write(
        env::var("R2R_READY_FILE").unwrap(),
        std::process::id().to_string(),
    )
    .unwrap();
    for line in BufReader::new(requests).lines() {
        let req: Value = serde_json::from_str(&line.unwrap()).unwrap();
        let body = req
            .get("body")
            .map_or_else(Body::empty, |v| Body::from(v.to_string()));
        let request = Request::builder()
            .method(req["method"].as_str().unwrap())
            .uri(req["path"].as_str().unwrap())
            .header("content-type", "application/json")
            .body(body)
            .unwrap();
        let res = router.clone().oneshot(request).await.unwrap();
        let status = res.status().as_u16();
        let content_type = res
            .headers()
            .get("content-type")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .to_owned();
        let bytes = to_bytes(res.into_body(), 1 << 20).await.unwrap();
        let body: Value = serde_json::from_slice(&bytes)
            .unwrap_or_else(|_| Value::String(String::from_utf8_lossy(&bytes).into_owned()));
        writeln!(
            responses,
            "{}",
            json!({"status":status, "body":body, "content_type":content_type})
        )
        .unwrap();
        responses.flush().unwrap();
    }
}
