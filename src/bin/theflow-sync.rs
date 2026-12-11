//! Single-account change log. Put a TLS reverse proxy in front of the loopback listener.
use axum::{
    Json, Router,
    extract::{Query, State},
    http::{HeaderMap, StatusCode},
    routing::{get, post},
};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior, params};
use serde::Deserialize;
#[cfg(test)]
use uuid::Uuid;

use tf_scratch::db::journal::{Action, Entry, apply_server_action};
#[derive(Clone)]
struct Server {
    database: String,
    token: String,
}
#[derive(Deserialize)]
struct Cursor {
    after: i64,
}
type Failure = (StatusCode, &'static str);
const DB_ERROR: Failure = (StatusCode::INTERNAL_SERVER_ERROR, "database unavailable");
fn authorize(headers: &HeaderMap, state: &Server) -> Result<(), Failure> {
    if headers
        .get("Authorization")
        .and_then(|s| s.to_str().ok())
        .and_then(|s| s.strip_prefix("Bearer "))
        == Some(state.token.as_str())
    {
        Ok(())
    } else {
        Err((StatusCode::UNAUTHORIZED, "invalid bearer token"))
    }
}
fn apply(conn: &mut Connection, action: Action) -> Result<i64, Failure> {
    let body = serde_json::to_string(&action).map_err(|_| DB_ERROR)?;
    let id = action.id.to_string();
    let tx = conn
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(|_| DB_ERROR)?;
    if let Some((cursor, existing)) = tx
        .query_row("SELECT cursor,body FROM actions WHERE id=?", [&id], |r| {
            Ok((r.get(0)?, r.get::<_, String>(1)?))
        })
        .optional()
        .map_err(|_| DB_ERROR)?
    {
        return if body == existing {
            Ok(cursor)
        } else {
            Err((StatusCode::CONFLICT, "action ID reused"))
        };
    }
    if action.changes.is_empty() {
        return Err((StatusCode::BAD_REQUEST, "empty action"));
    }
    let mut seen = std::collections::HashSet::new();
    for change in &action.changes {
        if !seen.insert(change.entity) {
            return Err((StatusCode::BAD_REQUEST, "duplicate entity"));
        }
        let entity = change.entity.to_string();
        let revision: i64 = tx
            .query_row("SELECT revision FROM entities WHERE id=?", [&entity], |r| {
                r.get(0)
            })
            .optional()
            .map_err(|_| DB_ERROR)?
            .unwrap_or(0);
        if revision != change.base_revision {
            return Err((StatusCode::CONFLICT, "pull latest changes"));
        }
        tx.execute("INSERT INTO entities(id,revision) VALUES(?,1) ON CONFLICT(id) DO UPDATE SET revision=revision+1", [&entity]).map_err(|_|DB_ERROR)?;
    }
    apply_server_action(&tx, &action)
        .map_err(|_| (StatusCode::CONFLICT, "invalid change or changed dependency"))?;
    tx.execute(
        "INSERT INTO actions(id,body) VALUES(?,?)",
        params![id, body],
    )
    .map_err(|_| DB_ERROR)?;
    let cursor = tx.last_insert_rowid();
    tx.commit().map_err(|_| DB_ERROR)?;
    Ok(cursor)
}
async fn push(
    State(s): State<Server>,
    headers: HeaderMap,
    Json(action): Json<Action>,
) -> Result<Json<i64>, Failure> {
    authorize(&headers, &s)?;
    tokio::task::spawn_blocking(move || {
        apply(
            &mut Connection::open(s.database).map_err(|_| DB_ERROR)?,
            action,
        )
        .map(Json)
    })
    .await
    .map_err(|_| DB_ERROR)?
}
async fn pull(
    State(s): State<Server>,
    headers: HeaderMap,
    Query(q): Query<Cursor>,
) -> Result<Json<Vec<Entry>>, Failure> {
    authorize(&headers, &s)?;
    tokio::task::spawn_blocking(move || {
        let conn = Connection::open(s.database).map_err(|_| DB_ERROR)?;
        let mut stmt = conn
            .prepare("SELECT cursor,body FROM actions WHERE cursor>? ORDER BY cursor LIMIT 100")
            .map_err(|_| DB_ERROR)?;
        let rows = stmt
            .query_map([q.after], |r| {
                Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?))
            })
            .map_err(|_| DB_ERROR)?;
        let mut entries = Vec::new();
        for row in rows {
            let (cursor, body) = row.map_err(|_| DB_ERROR)?;
            entries.push(Entry {
                cursor,
                action: serde_json::from_str(&body).map_err(|_| DB_ERROR)?,
            });
        }
        Ok(Json(entries))
    })
    .await
    .map_err(|_| DB_ERROR)?
}
const SCHEMA: &str = "CREATE TABLE IF NOT EXISTS actions(cursor INTEGER PRIMARY KEY,id TEXT UNIQUE NOT NULL,body TEXT NOT NULL);CREATE TABLE IF NOT EXISTS entities(id TEXT PRIMARY KEY,revision INTEGER NOT NULL);";
#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let token = std::env::var("THEFLOW_SYNC_TOKEN")?;
    if token.trim().is_empty() {
        return Err("empty bearer token".into());
    }
    let database = std::env::args()
        .nth(1)
        .ok_or("usage: theflow-sync SERVER_DATABASE")?;
    tf_scratch::db::sqlite_db::Db::connect(&database)?;
    Connection::open(&database)?.execute_batch(SCHEMA)?;
    let app = router(Server { database, token });
    axum::serve(tokio::net::TcpListener::bind("127.0.0.1:8732").await?, app).await?;
    Ok(())
}
fn router(state: Server) -> Router {
    Router::new()
        .route("/v1/actions", post(push).merge(get(pull)))
        .with_state(state)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn replay_and_conflict_are_atomic() {
        let mut conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(include_str!("../../db/migrations/001.sql"))
            .unwrap();
        conn.execute_batch(include_str!("../../db/migrations/002.sql"))
            .unwrap();
        conn.execute_batch(include_str!("../../db/migrations/003.sql"))
            .unwrap();
        conn.execute_batch(include_str!("../../db/migrations/004.sql"))
            .unwrap();
        conn.execute_batch(include_str!("../../db/migrations/005.sql"))
            .unwrap();
        conn.execute_batch(include_str!("../../db/migrations/006.sql"))
            .unwrap();
        conn.execute_batch(include_str!("../../db/migrations/007.sql")).unwrap();
        conn.execute_batch(include_str!("../../db/migrations/008.sql")).unwrap();
        conn.execute_batch(include_str!("../../db/migrations/009.sql")).unwrap();
        conn.execute_batch(SCHEMA).unwrap();
        let entity = Uuid::new_v4();
        let id = Uuid::new_v4();
        let action = |id| Action {
            id,
            changes: vec![tf_scratch::db::journal::Change {
                entity,
                base_revision: 0,
                value: None,
            }],
        };
        assert_eq!(apply(&mut conn, action(id)), Ok(1));
        assert_eq!(apply(&mut conn, action(id)), Ok(1));
        assert_eq!(
            apply(&mut conn, action(Uuid::new_v4())).unwrap_err().0,
            StatusCode::CONFLICT
        );
    }

    #[tokio::test]
    async fn http_auth_replay_pull_and_restored_backup() {
        use axum::{
            body::{Body, to_bytes},
            http::Request,
        };
        use tower::ServiceExt;
        let temp = std::env::temp_dir();
        let path = temp.join(Uuid::new_v4().to_string());
        let backup = temp.join(Uuid::new_v4().to_string());
        tf_scratch::db::sqlite_db::Db::connect(&path).unwrap();
        Connection::open(&path)
            .unwrap()
            .execute_batch(SCHEMA)
            .unwrap();
        let app = router(Server {
            database: path.to_str().unwrap().into(),
            token: "test".into(),
        });
        let mut local = tf_scratch::db::sqlite_db::Db::connect(":memory:").unwrap();
        local.capture("Call from airport", None).unwrap();
        let action = local.pending_actions().unwrap().remove(0);
        let unauthorized = app
            .clone()
            .oneshot(
                Request::get("/v1/actions?after=0")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(unauthorized.status(), StatusCode::UNAUTHORIZED);
        for _ in 0..2 {
            let request = Request::post("/v1/actions")
                .header("content-type", "application/json")
                .header("authorization", "Bearer test")
                .body(Body::from(serde_json::to_vec(&action).unwrap()))
                .unwrap();
            let response = app.clone().oneshot(request).await.unwrap();
            assert_eq!(response.status(), StatusCode::OK);
            assert_eq!(
                to_bytes(response.into_body(), 1024).await.unwrap().as_ref(),
                b"1"
            );
        }
        Connection::open(&path)
            .unwrap()
            .execute("VACUUM INTO ?", [backup.to_str().unwrap()])
            .unwrap();
        let restored = router(Server {
            database: backup.to_str().unwrap().into(),
            token: "test".into(),
        });
        let response = restored
            .oneshot(
                Request::get("/v1/actions?after=0")
                    .header("authorization", "Bearer test")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        let entries: Vec<Entry> =
            serde_json::from_slice(&to_bytes(response.into_body(), 100_000).await.unwrap())
                .unwrap();
        assert_eq!(entries.len(), 1);
        local.accept_entry(&entries[0]).unwrap();
        assert!(local.pending_actions().unwrap().is_empty());
        std::fs::remove_file(path).unwrap();
        std::fs::remove_file(backup).unwrap();
    }
}
