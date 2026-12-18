use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use collab::core::collab::DataSource;
use collab::core::origin::CollabOrigin;
use collab::preclude::Collab;
use collab_entity::CollabType;
use collab_folder::ViewLayout;
use collab_integrate::CollabKVDB;
use collab_plugins::local_storage::kv::KVTransactionDB;
use collab_plugins::local_storage::kv::doc::CollabKVAction;
use flowy_database2::DatabaseManager;
use flowy_document::manager::DocumentManager;
use flowy_error::FlowyError;
use flowy_folder::manager::{FolderManager, RemoteSyncView};
use flowy_user::services::authenticate_user::AuthenticateUser;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Weak};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tracing::{debug, warn};
use uuid::Uuid;

// Local wake-check interval is 1.5s (pure local filesystem stat, 0 Firestore reads);
// remote head check runs every 15s unless woken immediately by wake flag or local edits.
const LOCAL_TICK_INTERVAL: Duration = Duration::from_millis(1500);
const REMOTE_POLL_INTERVAL_MS: i64 = 15_000;
const TOMBSTONE_TTL_MS: i64 = 30 * 24 * 3600 * 1000;
const SESSION_FILE_NAME: &str = "firebase_session.json";
const CURSOR_FILE_NAME: &str = "firebase_sync_cursor_v2.json";
const WAKE_FLAG_FILE_NAME: &str = "firebase_sync_wake.flag";
const STATUS_FILE_NAME: &str = "firebase_sync_status.json";
// Firestore forbids document IDs matching `__.*__` (HTTP 400 INVALID_ARGUMENT).
const FOLDER_TREE_OBJECT_ID: &str = "notely_folder_tree_v1";
const LEGACY_FOLDER_TREE_OBJECT_ID: &str = "__notely_folder_tree__";

#[derive(Debug, Clone, Serialize, Deserialize)]
struct FirebaseSession {
  uid: String,
  id_token: String,
  refresh_token: String,
  expires_at_ms: i64,
  #[serde(default)]
  email: String,
  #[serde(default)]
  display_name: String,
  api_key: String,
  project_id: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct PersistentSyncCursor {
  #[serde(default)]
  uid: String,
  #[serde(default)]
  last_pulled_ms: i64,
  #[serde(default)]
  bootstrap_done: bool,
  #[serde(default)]
  pushed_hashes: HashMap<String, u64>,
  #[serde(default)]
  remote_seen_ts: HashMap<String, i64>,
  #[serde(default)]
  known_view_ids: HashSet<String>,
  #[serde(default)]
  tombstones_ms: HashMap<String, i64>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct RustSyncStatus {
  last_success_ms: i64,
  last_error: String,
  last_pulled_ms: i64,
  pushed_objects: usize,
  bootstrap_done: bool,
}

fn now_ms() -> i64 {
  SystemTime::now()
    .duration_since(UNIX_EPOCH)
    .map(|d| d.as_millis() as i64)
    .unwrap_or(0)
}

fn hash_bytes(bytes: &[u8]) -> u64 {
  let mut hasher = DefaultHasher::new();
  bytes.hash(&mut hasher);
  hasher.finish()
}

pub fn spawn_sync_loop(
  storage_path: String,
  device_id: String,
  authenticate_user: Weak<AuthenticateUser>,
  folder_manager: Weak<FolderManager>,
  document_manager: Weak<DocumentManager>,
  database_manager: Weak<DatabaseManager>,
) {
  tokio::spawn(async move {
    let base_dir = PathBuf::from(&storage_path);
    let session_path = base_dir.join(SESSION_FILE_NAME);
    let cursor_path = base_dir.join(CURSOR_FILE_NAME);
    let wake_flag_path = base_dir.join(WAKE_FLAG_FILE_NAME);
    let status_path = base_dir.join(STATUS_FILE_NAME);

    let client = reqwest::Client::builder()
      .timeout(Duration::from_secs(15))
      .build()
      .unwrap_or_default();

    let mut cursor = load_cursor(&cursor_path).await;
    let mut last_remote_poll_ms: i64 = 0;
    let mut last_wake_content = String::new();

    loop {
      tokio::time::sleep(LOCAL_TICK_INTERVAL).await;

      let Some(auth_user) = authenticate_user.upgrade() else {
        break;
      };
      let Some(folder_mgr) = folder_manager.upgrade() else {
        break;
      };
      let doc_mgr = document_manager.upgrade();
      let db_mgr = database_manager.upgrade();

      let mut session = match load_session(&session_path).await {
        Some(s) => s,
        None => continue,
      };

      if session.uid.is_empty() || session.id_token.is_empty() {
        continue;
      }

      if cursor.uid != session.uid {
        cursor = PersistentSyncCursor {
          uid: session.uid.clone(),
          ..Default::default()
        };
        last_remote_poll_ms = 0;
      }

      // Resolve device_id consistently; fallback cleanly if startup device_id was empty.
      let effective_device_id = if device_id.trim().is_empty() {
        format!("rust_{}", session.uid.chars().take(8).collect::<String>())
      } else {
        device_id.clone()
      };

      if session.expires_at_ms - now_ms() < 5 * 60 * 1000 && !session.refresh_token.is_empty() {
        if let Err(err) = refresh_id_token(&client, &mut session, &session_path).await {
          warn!("[FirebaseSync] token refresh failed: {}", err);
          write_status(
            &status_path,
            RustSyncStatus {
              last_success_ms: 0,
              last_error: format!("Session refresh failed: {}", err),
              last_pulled_ms: cursor.last_pulled_ms,
              pushed_objects: cursor.pushed_hashes.len(),
              bootstrap_done: cursor.bootstrap_done,
            },
          )
          .await;
          continue;
        }
      }

      let wake_now = tokio::fs::read_to_string(&wake_flag_path)
        .await
        .unwrap_or_default();
      let woken_by_signal = !wake_now.is_empty() && wake_now != last_wake_content;
      if woken_by_signal {
        last_wake_content = wake_now;
      }

      let cur_ms = now_ms();
      let should_check_remote = !cursor.bootstrap_done
        || woken_by_signal
        || (cur_ms - last_remote_poll_ms >= REMOTE_POLL_INTERVAL_MS);

      if should_check_remote {
        last_remote_poll_ms = cur_ms;
      }

      match sync_once(
        &client,
        &session,
        &effective_device_id,
        &auth_user,
        &folder_mgr,
        doc_mgr.as_ref(),
        db_mgr.as_ref(),
        &mut cursor,
        should_check_remote,
        woken_by_signal,
      )
      .await
      {
        Ok(dirty) => {
          if dirty || woken_by_signal {
            let _ = save_cursor(&cursor_path, &cursor).await;
          }
          if should_check_remote || dirty {
            write_status(
              &status_path,
              RustSyncStatus {
                last_success_ms: now_ms(),
                last_error: String::new(),
                last_pulled_ms: cursor.last_pulled_ms,
                pushed_objects: cursor.pushed_hashes.len(),
                bootstrap_done: cursor.bootstrap_done,
              },
            )
            .await;
          }
        },
        Err(err) => {
          debug!("[FirebaseSync] sync cycle error: {}", err);
          write_status(
            &status_path,
            RustSyncStatus {
              last_success_ms: 0,
              last_error: err.to_string(),
              last_pulled_ms: cursor.last_pulled_ms,
              pushed_objects: cursor.pushed_hashes.len(),
              bootstrap_done: cursor.bootstrap_done,
            },
          )
          .await;
        },
      }
    }
  });
}

async fn load_session(path: &Path) -> Option<FirebaseSession> {
  let bytes = tokio::fs::read(path).await.ok()?;
  serde_json::from_slice::<FirebaseSession>(&bytes).ok()
}

async fn load_cursor(path: &Path) -> PersistentSyncCursor {
  if let Ok(bytes) = tokio::fs::read(path).await {
    if let Ok(parsed) = serde_json::from_slice::<PersistentSyncCursor>(&bytes) {
      return parsed;
    }
  }
  PersistentSyncCursor::default()
}

async fn save_cursor(path: &Path, cursor: &PersistentSyncCursor) -> anyhow::Result<()> {
  let tmp = path.with_extension("json.tmp");
  let bytes = serde_json::to_vec(cursor)?;
  tokio::fs::write(&tmp, bytes).await?;
  tokio::fs::rename(&tmp, path).await?;
  Ok(())
}

async fn write_status(path: &Path, status: RustSyncStatus) {
  if let Ok(bytes) = serde_json::to_vec(&status) {
    let tmp = path.with_extension("json.tmp");
    if tokio::fs::write(&tmp, bytes).await.is_ok() {
      let _ = tokio::fs::rename(&tmp, path).await;
    }
  }
}

async fn refresh_id_token(
  client: &reqwest::Client,
  session: &mut FirebaseSession,
  path: &Path,
) -> anyhow::Result<()> {
  let url = format!(
    "https://securetoken.googleapis.com/v1/token?key={}",
    session.api_key
  );
  let resp = client
    .post(&url)
    .form(&[
      ("grant_type", "refresh_token"),
      ("refresh_token", session.refresh_token.as_str()),
    ])
    .send()
    .await?
    .error_for_status()?
    .json::<Value>()
    .await?;

  if let Some(new_token) = resp.get("id_token").and_then(|v| v.as_str()) {
    session.id_token = new_token.to_string();
  }
  if let Some(new_refresh) = resp.get("refresh_token").and_then(|v| v.as_str()) {
    session.refresh_token = new_refresh.to_string();
  }
  let expires_in: i64 = resp
    .get("expires_in")
    .and_then(|v| v.as_str())
    .and_then(|s| s.parse().ok())
    .unwrap_or(3600);
  session.expires_at_ms = now_ms() + expires_in * 1000;

  let json_bytes = serde_json::to_vec(session)?;
  tokio::fs::write(path, json_bytes).await?;
  Ok(())
}

async fn fetch_rust_head_ts(client: &reqwest::Client, session: &FirebaseSession) -> Option<i64> {
  let url = format!(
    "https://firestore.googleapis.com/v1/projects/{}/databases/(default)/documents/users/{}/sync_meta/rust_head",
    session.project_id, session.uid
  );
  let resp = client
    .get(&url)
    .bearer_auth(&session.id_token)
    .send()
    .await
    .ok()?;
  if !resp.status().is_success() {
    return None;
  }
  let body = resp.json::<Value>().await.ok()?;
  body
    .get("fields")
    .and_then(|f| f.get("updatedAt"))
    .and_then(|u| u.get("integerValue"))
    .and_then(|v| v.as_str())
    .and_then(|s| s.parse::<i64>().ok())
}

async fn update_rust_head(
  client: &reqwest::Client,
  session: &FirebaseSession,
  ts: i64,
  device_id: &str,
) {
  let url = format!(
    "https://firestore.googleapis.com/v1/projects/{}/databases/(default)/documents/users/{}/sync_meta/rust_head",
    session.project_id, session.uid
  );
  let payload = json!({
    "fields": {
      "updatedAt": { "integerValue": ts.to_string() },
      "deviceId": { "stringValue": device_id },
      "uid": { "stringValue": session.uid }
    }
  });
  let _ = client
    .patch(&url)
    .bearer_auth(&session.id_token)
    .json(&payload)
    .send()
    .await;
}

/// Cursor-based incremental query on `users/{uid}/collabs` ordered by `updatedAt`.
/// Falls back to full paginated collection list cleanly during first bootstrap.
async fn fetch_remote_collabs_since(
  client: &reqwest::Client,
  session: &FirebaseSession,
  since_ms: i64,
) -> anyhow::Result<Vec<Value>> {
  if since_ms > 0 {
    let query_url = format!(
      "https://firestore.googleapis.com/v1/projects/{}/databases/(default)/documents/users/{}:runQuery",
      session.project_id, session.uid
    );
    let body = json!({
      "structuredQuery": {
        "from": [{ "collectionId": "collabs" }],
        "where": {
          "fieldFilter": {
            "field": { "fieldPath": "updatedAt" },
            "op": "GREATER_THAN",
            "value": { "integerValue": since_ms.to_string() }
          }
        },
        "orderBy": [{
          "field": { "fieldPath": "updatedAt" },
          "direction": "ASCENDING"
        }],
        "limit": 200
      }
    });
    if let Ok(resp) = client
      .post(&query_url)
      .bearer_auth(&session.id_token)
      .json(&body)
      .send()
      .await
    {
      if resp.status().is_success() {
        if let Ok(rows) = resp.json::<Vec<Value>>().await {
          let mut out = Vec::new();
          for row in rows {
            if let Some(doc) = row.get("document") {
              out.push(doc.clone());
            }
          }
          return Ok(out);
        }
      }
    }
  }

  Ok(fetch_all_remote_collabs(client, session).await)
}

async fn fetch_all_remote_collabs(
  client: &reqwest::Client,
  session: &FirebaseSession,
) -> Vec<Value> {
  let mut all_docs = Vec::new();
  let mut page_token: Option<String> = None;

  for _ in 0..25 {
    let mut url = format!(
      "https://firestore.googleapis.com/v1/projects/{}/databases/(default)/documents/users/{}/collabs?pageSize=200",
      session.project_id, session.uid
    );
    if let Some(ref token) = page_token {
      url.push_str("&pageToken=");
      url.push_str(token);
    }

    let Ok(resp) = client
      .get(&url)
      .bearer_auth(&session.id_token)
      .send()
      .await
    else {
      break;
    };
    if !resp.status().is_success() {
      let status = resp.status();
      let err_body = resp.text().await.unwrap_or_default();
      warn!(
        "[FirebaseSync] GET collabs failed HTTP {}: {}",
        status, err_body
      );
      break;
    }
    let Ok(body) = resp.json::<Value>().await else {
      break;
    };
    if let Some(docs) = body.get("documents").and_then(|d| d.as_array()) {
      all_docs.extend(docs.iter().cloned());
    }
    page_token = body
      .get("nextPageToken")
      .and_then(|t| t.as_str())
      .map(|s| s.to_string());
    if page_token.is_none() {
      break;
    }
  }
  all_docs
}

#[allow(clippy::too_many_arguments)]
async fn patch_collab_doc(
  client: &reqwest::Client,
  session: &FirebaseSession,
  object_id: &str,
  collab_type: &str,
  b64: &str,
  device_id: &str,
  workspace_id: &str,
  deleted: bool,
  ts_ms: i64,
) -> bool {
  let patch_url = format!(
    "https://firestore.googleapis.com/v1/projects/{}/databases/(default)/documents/users/{}/collabs/{}",
    session.project_id, session.uid, object_id
  );
  let payload = json!({
    "fields": {
      "objectId": { "stringValue": object_id },
      "collabType": { "stringValue": collab_type },
      "encodedCollab": { "stringValue": b64 },
      "updatedAt": { "integerValue": ts_ms.to_string() },
      "deviceId": { "stringValue": device_id },
      "workspaceId": { "stringValue": workspace_id },
      "deleted": { "booleanValue": deleted }
    }
  });

  match client
    .patch(&patch_url)
    .bearer_auth(&session.id_token)
    .json(&payload)
    .send()
    .await
  {
    Ok(res) if res.status().is_success() => true,
    Ok(res) => {
      let status = res.status();
      let err_body = res.text().await.unwrap_or_default();
      warn!(
        "[FirebaseSync] PATCH {} failed HTTP {}: {}",
        object_id, status, err_body
      );
      false
    },
    Err(err) => {
      warn!("[FirebaseSync] PATCH {} error: {}", object_id, err);
      false
    },
  }
}

#[allow(clippy::too_many_arguments)]
async fn sync_once(
  client: &reqwest::Client,
  session: &FirebaseSession,
  device_id: &str,
  auth_user: &Arc<AuthenticateUser>,
  folder_mgr: &Arc<FolderManager>,
  doc_mgr: Option<&Arc<DocumentManager>>,
  db_mgr: Option<&Arc<DatabaseManager>>,
  cursor: &mut PersistentSyncCursor,
  should_check_remote: bool,
  force_pull: bool,
) -> anyhow::Result<bool> {
  let uid = auth_user.user_id()?;
  let workspace_id = auth_user.workspace_id()?.to_string();
  let collab_db = auth_user
    .get_collab_db(uid)?
    .upgrade()
    .ok_or_else(|| anyhow::anyhow!("collab_db dropped"))?;

  let mut cursor_dirty = false;
  let mut pushed_any = false;
  let mut max_pushed_ts = 0i64;

  // 1. Pull remote updates ONLY when head advanced (1 read when idle!) or bootstrap pending.
  if should_check_remote {
    let head_ts = fetch_rust_head_ts(client, session).await;
    let need_pull = force_pull
      || !cursor.bootstrap_done
      || head_ts.map(|h| h > cursor.last_pulled_ms).unwrap_or(true);

    if need_pull {
      let query_since = if cursor.bootstrap_done {
        cursor.last_pulled_ms
      } else {
        0
      };
      let remote_docs = fetch_remote_collabs_since(client, session, query_since).await?;
      let mut pending_folder_tree: Option<(i64, Vec<u8>)> = None;
      let mut deleted_view_ids: Vec<String> = Vec::new();
      let mut highest_pulled = cursor.last_pulled_ms;

      for doc in &remote_docs {
        let Some(fields) = doc.get("fields") else {
          continue;
        };
        let object_id = fields
          .get("objectId")
          .and_then(|f| f.get("stringValue"))
          .and_then(|v| v.as_str())
          .unwrap_or("");
        let collab_type_str = fields
          .get("collabType")
          .and_then(|f| f.get("stringValue"))
          .and_then(|v| v.as_str())
          .unwrap_or("");
        let remote_device = fields
          .get("deviceId")
          .and_then(|f| f.get("stringValue"))
          .and_then(|v| v.as_str())
          .unwrap_or("");
        let remote_updated: i64 = fields
          .get("updatedAt")
          .and_then(|f| f.get("integerValue"))
          .and_then(|v| v.as_str())
          .and_then(|s| s.parse().ok())
          .unwrap_or(0);
        let is_deleted = fields
          .get("deleted")
          .and_then(|f| f.get("booleanValue"))
          .and_then(|v| v.as_bool())
          .unwrap_or(false);
        let encoded_b64 = fields
          .get("encodedCollab")
          .and_then(|f| f.get("stringValue"))
          .and_then(|v| v.as_str())
          .unwrap_or("");

        if remote_updated > highest_pulled {
          highest_pulled = remote_updated;
        }
        if object_id.is_empty() || remote_device == device_id {
          continue;
        }

        if is_deleted {
          let prev_seen = *cursor.remote_seen_ts.get(object_id).unwrap_or(&0);
          if remote_updated > prev_seen {
            cursor.tombstones_ms.insert(object_id.to_string(), remote_updated);
            cursor.remote_seen_ts.insert(object_id.to_string(), remote_updated);
            cursor.known_view_ids.remove(object_id);
            deleted_view_ids.push(object_id.to_string());
            cursor_dirty = true;
          }
          continue;
        }

        // Reject resurrection of items deleted more recently locally.
        if let Some(&tomb_ts) = cursor.tombstones_ms.get(object_id) {
          if remote_updated <= tomb_ts {
            continue;
          }
        }

        if encoded_b64.is_empty() {
          continue;
        }
        let prev_ts = *cursor.remote_seen_ts.get(object_id).unwrap_or(&0);
        if remote_updated <= prev_ts {
          continue;
        }

        let Ok(remote_bytes) = BASE64.decode(encoded_b64) else {
          continue;
        };

        if object_id == FOLDER_TREE_OBJECT_ID || object_id == LEGACY_FOLDER_TREE_OBJECT_ID {
          pending_folder_tree = Some((remote_updated, remote_bytes));
          continue;
        }

        // Dart v2 extras & old monolith payloads are handled in NotelySyncEngine.
        if object_id.starts_with("__notely_")
          || object_id.starts_with("notely_workspace_")
          || collab_type_str == "NotelyExtras"
        {
          continue;
        }

        if collab_type_str == "Folder" && object_id != workspace_id {
          cursor.remote_seen_ts.insert(object_id.to_string(), remote_updated);
          cursor_dirty = true;
          continue;
        }

        if collab_type_str == "Document" {
          if let Some(dm) = doc_mgr {
            if let Ok(doc_uuid) = Uuid::parse_str(object_id) {
              let _ = dm.apply_remote_doc_state(&doc_uuid, &remote_bytes).await;
            }
          }
        } else if let Some(dbm) = db_mgr {
          let ct = match collab_type_str {
            "WorkspaceDatabase" => Some(CollabType::WorkspaceDatabase),
            "Database" => Some(CollabType::Database),
            "DatabaseRow" => Some(CollabType::DatabaseRow),
            _ => None,
          };
          if let Some(ct_enum) = ct {
            let _ = dbm
              .apply_remote_database_collab(object_id, ct_enum, &remote_bytes)
              .await;
          }
        }

        let db_clone = collab_db.clone();
        let ws = workspace_id.clone();
        let oid = object_id.to_string();
        let rb = remote_bytes;
        let merged_hash = tokio::task::spawn_blocking(move || {
          merge_remote_collab(&db_clone, uid, &ws, &oid, rb)
        })
        .await
        .ok()
        .flatten();

        if let Some(h) = merged_hash {
          cursor.pushed_hashes.insert(object_id.to_string(), h);
          cursor.remote_seen_ts.insert(object_id.to_string(), remote_updated);
          cursor_dirty = true;
        }
      }

      // Apply canonical cross-device folder tree & delete tombstones AFTER CRDTs merge.
      if let Some((tree_ts, tree_bytes)) = pending_folder_tree {
        if let Ok(mut remote_views) = serde_json::from_slice::<Vec<RemoteSyncView>>(&tree_bytes) {
          remote_views.retain(|rv| !cursor.tombstones_ms.contains_key(&rv.view.id));
          for rv in &remote_views {
            cursor.known_view_ids.insert(rv.view.id.clone());
          }
          let _ = folder_mgr.apply_remote_sync_views(remote_views).await;
          cursor.remote_seen_ts.insert(FOLDER_TREE_OBJECT_ID.to_string(), tree_ts);
          cursor_dirty = true;
        }
      }

      if !deleted_view_ids.is_empty() {
        let _ = folder_mgr.apply_remote_deleted_views(&deleted_view_ids).await;
        cursor_dirty = true;
      }

      if highest_pulled > cursor.last_pulled_ms {
        cursor.last_pulled_ms = highest_pulled;
        cursor_dirty = true;
      }
      if !cursor.bootstrap_done {
        cursor.bootstrap_done = true;
        cursor_dirty = true;
      }
    }
  }

  // 2. Detect permanently deleted views locally and emit explicit 30-day tombstones
  let mut active_view_ids = HashSet::new();
  let mut objects: Vec<(String, CollabType)> = Vec::new();
  if let Ok(views) = folder_mgr.get_all_views().await {
    for view in views {
      if view.id == workspace_id {
        continue;
      }
      active_view_ids.insert(view.id.clone());
      cursor.known_view_ids.insert(view.id.clone());
      let collab_type = match view.layout {
        ViewLayout::Document => CollabType::Document,
        ViewLayout::Grid | ViewLayout::Board | ViewLayout::Calendar => CollabType::Unknown,
        ViewLayout::Chat => continue,
      };
      if collab_type == CollabType::Document {
        objects.push((view.id.clone(), collab_type));
      }
    }
  }

  // Any previously known view missing from folder views was permanently deleted locally!
  let gone_views: Vec<String> = cursor
    .known_view_ids
    .iter()
    .filter(|id| !active_view_ids.contains(*id) && !cursor.tombstones_ms.contains_key(*id))
    .cloned()
    .collect();
  for gone_id in gone_views {
    let ts = now_ms();
    if patch_collab_doc(
      client,
      session,
      &gone_id,
      "Tombstone",
      "",
      device_id,
      &workspace_id,
      true,
      ts,
    )
    .await
    {
      cursor.tombstones_ms.insert(gone_id.clone(), ts);
      cursor.known_view_ids.remove(&gone_id);
      cursor.pushed_hashes.remove(&gone_id);
      pushed_any = true;
      max_pushed_ts = max_pushed_ts.max(ts);
      cursor_dirty = true;
    }
  }

  // Add real WorkspaceDatabase, Database (`database_id`), DatabaseRow, and row Document IDs!
  if let Some(dbm) = db_mgr {
    for pair in dbm.export_all_database_collab_objects().await {
      if !objects.iter().any(|(id, _)| id == &pair.0) {
        objects.push(pair);
      }
    }
  }

  // 3. Push canonical folder tree if changed
  if let Ok(export_views) = folder_mgr.export_sync_views().await {
    if let Ok(tree_bytes) = serde_json::to_vec(&export_views) {
      let tree_hash = hash_bytes(&tree_bytes);
      if cursor.pushed_hashes.get(FOLDER_TREE_OBJECT_ID) != Some(&tree_hash) {
        let b64 = BASE64.encode(&tree_bytes);
        let ts = now_ms();
        if b64.len() <= 900_000
          && patch_collab_doc(
            client,
            session,
            FOLDER_TREE_OBJECT_ID,
            "FolderTree",
            &b64,
            device_id,
            &workspace_id,
            false,
            ts,
          )
          .await
        {
          cursor.pushed_hashes.insert(FOLDER_TREE_OBJECT_ID.to_string(), tree_hash);
          pushed_any = true;
          max_pushed_ts = max_pushed_ts.max(ts);
          cursor_dirty = true;
        }
      }
    }
  }

  // 4. Push changed Documents, WorkspaceDatabase, Databases & Rows
  for (object_id, collab_type) in objects {
    if cursor.tombstones_ms.contains_key(&object_id) {
      continue;
    }
    let mut local_bytes: Option<Vec<u8>> = None;
    if collab_type == CollabType::Document {
      if let (Some(dm), Ok(doc_uuid)) = (doc_mgr, Uuid::parse_str(&object_id)) {
        local_bytes = dm.encode_live_doc_state(&doc_uuid).await;
      }
    }
    if local_bytes.is_none() {
      let db_clone = collab_db.clone();
      let ws = workspace_id.clone();
      let oid = object_id.clone();
      local_bytes = tokio::task::spawn_blocking(move || read_local_collab(&db_clone, uid, &ws, &oid))
        .await
        .ok()
        .flatten();
    }

    if let Some(bytes) = local_bytes {
      let h = hash_bytes(&bytes);
      if cursor.pushed_hashes.get(&object_id) == Some(&h) {
        continue;
      }

      let b64 = BASE64.encode(&bytes);
      if b64.len() > 900_000 {
        warn!("[FirebaseSync] collab {} exceeds 900KB Firestore limit ({} bytes); skipping snapshot", object_id, b64.len());
        continue;
      }

      let ct = format!("{:?}", collab_type);
      let ts = now_ms();
      if patch_collab_doc(
        client,
        session,
        &object_id,
        &ct,
        &b64,
        device_id,
        &workspace_id,
        false,
        ts,
      )
      .await
      {
        cursor.pushed_hashes.insert(object_id, h);
        pushed_any = true;
        max_pushed_ts = max_pushed_ts.max(ts);
        cursor_dirty = true;
      }
    }
  }

  // Prune expired tombstones (>30 days)
  let cutoff = now_ms() - TOMBSTONE_TTL_MS;
  let before_len = cursor.tombstones_ms.len();
  cursor.tombstones_ms.retain(|_, ts| *ts >= cutoff);
  if cursor.tombstones_ms.len() != before_len {
    cursor_dirty = true;
  }

  if pushed_any {
    update_rust_head(client, session, max_pushed_ts.max(now_ms()), device_id).await;
  }

  Ok(cursor_dirty)
}

fn read_local_collab(
  collab_db: &Arc<CollabKVDB>,
  uid: i64,
  workspace_id: &str,
  object_id: &str,
) -> Option<Vec<u8>> {
  let read_txn = collab_db.read_txn();
  if !read_txn.is_exist(uid, workspace_id, object_id) {
    return None;
  }
  let mut collab = Collab::new(uid, object_id, "firebase_sync", vec![], false);
  {
    let mut txn = collab.transact_mut();
    if read_txn
      .load_doc_with_txn(uid, workspace_id, object_id, &mut txn)
      .is_err()
    {
      return None;
    }
    txn.commit();
  }
  let encoded = collab
    .encode_collab_v1(|_| Ok::<_, FlowyError>(()))
    .ok()?;
  Some(encoded.doc_state.to_vec())
}

fn merge_remote_collab(
  collab_db: &Arc<CollabKVDB>,
  uid: i64,
  workspace_id: &str,
  object_id: &str,
  remote_doc_state: Vec<u8>,
) -> Option<u64> {
  let mut collab = Collab::new_with_source(
    CollabOrigin::Empty,
    object_id,
    DataSource::DocStateV1(remote_doc_state),
    vec![],
    false,
  )
  .ok()?;

  {
    let read_txn = collab_db.read_txn();
    if read_txn.is_exist(uid, workspace_id, object_id) {
      let mut txn = collab.transact_mut();
      let _ = read_txn.load_doc_with_txn(uid, workspace_id, object_id, &mut txn);
      txn.commit();
    }
  }

  let encoded = collab
    .encode_collab_v1(|_| Ok::<_, FlowyError>(()))
    .ok()?;
  let doc_bytes = encoded.doc_state.to_vec();
  let h = hash_bytes(&doc_bytes);

  let write_txn = collab_db.write_txn();
  write_txn
    .flush_doc(
      uid,
      workspace_id,
      object_id,
      encoded.state_vector.to_vec(),
      doc_bytes,
    )
    .ok()?;
  write_txn.commit_transaction().ok()?;
  Some(h)
}

#[cfg(test)]
mod tests {
  use super::*;

  #[test]
  fn persistent_cursor_round_trip_preserves_tombstones_and_hashes() {
    let mut cursor = PersistentSyncCursor {
      uid: "user_abc".to_string(),
      last_pulled_ms: 1_797_600_123_456,
      bootstrap_done: true,
      pushed_hashes: HashMap::from([("doc_1".to_string(), 987_654_321_u64)]),
      remote_seen_ts: HashMap::from([("doc_1".to_string(), 1_797_600_120_000)]),
      known_view_ids: HashSet::from(["view_1".to_string()]),
      tombstones_ms: HashMap::from([("view_2".to_string(), 1_797_600_100_000)]),
    };

    let json = serde_json::to_string(&cursor).expect("serialize cursor");
    let restored: PersistentSyncCursor =
      serde_json::from_str(&json).expect("deserialize cursor");

    assert_eq!(restored.uid, "user_abc");
    assert_eq!(restored.last_pulled_ms, 1_797_600_123_456);
    assert!(restored.bootstrap_done);
    assert_eq!(restored.pushed_hashes.get("doc_1"), Some(&987_654_321));
    assert!(restored.known_view_ids.contains("view_1"));
    assert!(restored.tombstones_ms.contains_key("view_2"));

    // Tombstones remain valid within 30 days and expire only past TOMBSTONE_TTL_MS.
    let now = 1_797_600_100_000 + TOMBSTONE_TTL_MS + 1;
    cursor
      .tombstones_ms
      .retain(|_, ts| now - *ts < TOMBSTONE_TTL_MS);
    assert!(cursor.tombstones_ms.is_empty());
  }

  #[test]
  fn hash_bytes_is_deterministic_and_distinct() {
    assert_eq!(hash_bytes(b"hello world"), hash_bytes(b"hello world"));
    assert_ne!(hash_bytes(b"hello world"), hash_bytes(b"hello world!"));
  }
}
