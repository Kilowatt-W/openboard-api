use axum::{Router, Json, extract::{DefaultBodyLimit, Path, State}, http::{HeaderMap, StatusCode, HeaderValue, header}, routing::{get,post}};
use openboard_core::{ffi, ProjectStore};
use serde_json::{Value,json};
use std::{sync::Arc,fs,time::{Duration,SystemTime,UNIX_EPOCH}};
use subtle::ConstantTimeEq;
use tower_http::{services::ServeDir,set_header::SetResponseHeaderLayer};

#[derive(Clone)]
struct Board {
    db: Arc<ProjectStore>,
    auth: Arc<String>,
    serial: Arc<std::sync::Mutex<()>>,
}

const METHODS: &str = "
projects create_project update_project set_project_archived move_project
tasks archived_tasks create_task update_task_from move_task set_task_status
archive_task restore_task delete_task task_history restore_change subtasks
labels create_label update_label delete_label set_task_labels
modules create_module update_module set_module_archived delete_module
cycles create_cycle update_cycle delete_cycle
lanes create_lane rename_lane move_lane delete_lane set_lane_status
pins pin_item unpin_item item_links create_item_link delete_item_link blocked_task_ids
time_entries start_timer stop_timer log_time delete_time_entry
export_json export_project_json import_json search_tasks attachments add_attachment remove_attachment attachment_path project_repository set_project_repository";

async fn api(State(board): State<Board>, Path(method): Path<String>, headers: HeaderMap,
             Json(args): Json<Value>) -> Result<Json<Value>,StatusCode> {
    let token = headers.get("authorization").ok_or(StatusCode::UNAUTHORIZED)?;
    if !bool::from(board.auth.as_bytes().ct_eq(token.as_bytes())) {
        return Err(StatusCode::UNAUTHORIZED);
    }
    if !METHODS.split_whitespace().any(|m| m == method) ||
       (method == "import_json" && args["mode"] != "merge") {
        return Err(StatusCode::FORBIDDEN);
    }
    let actor=headers.get("x-board-user").and_then(|h|h.to_str().ok()).unwrap_or("web").to_owned();
    tokio::task::spawn_blocking(move || {
        let _guard=board.serial.lock().unwrap_or_else(|e|e.into_inner());
        board.db.set_actor(actor);
        Json(ffi::call(&board.db, &method, &args))
    })
        .await.map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)
}

fn backup(db: &Arc<ProjectStore>) -> std::io::Result<()> {
    let day = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs()/86400;
    let path = format!("/data/backups/{day}.json");
    if std::path::Path::new(&path).exists() { return Ok(()); }
    let result = ffi::call(db,"export_json",&json!({}));
    let data = result["ok"].as_str().ok_or_else(||std::io::Error::other("Export fehlgeschlagen"))?;
    fs::write(format!("{path}.tmp"),data)?;
    fs::rename(format!("{path}.tmp"),path)?;
    for item in fs::read_dir("/data/backups")? {
        let file = item?.path();
        if file.extension().is_some_and(|e| e=="json") &&
           file.file_stem().and_then(|v|v.to_str()?.parse::<u64>().ok()).is_some_and(|n| n<day.saturating_sub(29)) {
            fs::remove_file(file)?;
        }
    }
    Ok(())
}

#[tokio::main]
async fn main() {
    if std::env::args().nth(1).as_deref()==Some("--cli") {
        std::process::exit(openboard_core::cli::run(std::env::args().skip(2).collect()));
    }
    let key=std::env::var("BOARD_PASSWORD").expect("BOARD_PASSWORD");
    assert!(key.len()>=16 && key.bytes().all(|b|b.is_ascii_graphic()),"Passwort benötigt mindestens 16 ASCII-Zeichen ohne Leerzeichen");
    fs::create_dir_all("/data/backups").unwrap();
    let db=ProjectStore::open("/data/OpenBoard.sqlite".into()).unwrap();
    let copy=db.clone();
    std::thread::spawn(move || loop {
        if let Err(e)=backup(&copy) { eprintln!("Backup: {e}"); }
        std::thread::sleep(Duration::from_secs(3600));
    });
    let app=Router::new()
        .route("/health",get(||async{"ok"}))
        .route("/api/{method}",post(api))
        .fallback_service(ServeDir::new("static"))
        .layer(DefaultBodyLimit::max(32*1024*1024))
        .layer(SetResponseHeaderLayer::overriding(header::CONTENT_SECURITY_POLICY, HeaderValue::from_static("default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'")))
        .with_state(Board{db,serial:Arc::new(std::sync::Mutex::new(())),auth:Arc::new(format!("Bearer {key}"))});
    let socket=tokio::net::TcpListener::bind("127.0.0.1:8081").await.unwrap();
    axum::serve(socket,app).await.unwrap();
}

#[test]
fn board_roundtrip() {
    let store = ProjectStore::open(":memory:".into()).unwrap();
    let call = |method: &str, args: Value| {
        let reply = ffi::call(&store, method, &args);
        assert!(reply.get("ok").is_some(), "{method} failed: {reply}");
        reply["ok"].clone()
    };
    let project = call("create_project",json!({"name":"Webprojekt"}));
    let scope = json!({"project_id":project["id"]});
    let lanes = call("lanes",scope.clone());
    let task = call("create_task",json!({"title":"Karte","lane_id":lanes[0]["id"],"at_top":false,"parent_id":null}));
    let mut edited = task.clone();
    edited["notes"] = json!("Notiz");
    call("update_task_from",json!({"base":task,"task":edited}));
    call("move_task",json!({"id":task["id"],"lane_id":lanes[1]["id"],"index":0}));
    assert_eq!(call("tasks",scope.clone())[0]["notes"],"Notiz");
    for method in ["labels","modules","cycles","pins","archived_tasks","blocked_task_ids"] {
        assert!(call(method,scope.clone()).is_array());
    }
    let export = call("export_json",json!({}));
    assert!(export.is_string());
    let restored = ProjectStore::open(":memory:".into()).unwrap();
    let result = ffi::call(&restored,"import_json",&json!({"json":export,"mode":"merge"}));
    assert!(result.get("ok").is_some(), "{result}");
    assert_eq!(ffi::call(&restored,"tasks",&scope)["ok"][0]["title"],"Karte");
}
