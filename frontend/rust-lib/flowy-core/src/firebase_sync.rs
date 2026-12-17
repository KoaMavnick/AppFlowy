use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use collab::core::collab::DataSource;
use collab::core::origin::CollabOrigin;
use collab::preclude::Collab;
use collab_entity::CollabType;
use collab_folder::ViewLayout;
use collab_integrate::CollabKVDB;
use collab_plugins::local_storage::kv::KVTransactionDB;
use collab_plugins::local_storage::kv::doc::CollabKVAction;
use flowy_document::manager::DocumentManager;
use flowy_error::FlowyError;
use flowy_folder::manager::{FolderManager, RemoteSyncView};
use flowy_user::services::authenticate_user::AuthenticateUser;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::HashMap;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Weak};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tracing::{debug, warn};
use uuid::Uuid;

const SYNC_INTERVAL: Duration = Duration::from_millis(1200);
const SESSION_FILE_NAME: &str = "firebase_session.json";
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
) {
  tokio::spawn(async move {
    let session_path = PathBuf::from(&storage_path).join(SESSION_FILE_NAME);
    let client = reqwest::Client::builder()
      .timeout(Duration::from_secs(15))
      .build()
      .unwrap_or_default();

    let mut pushed_hashes: HashMap<String, u64> = HashMap::new();
    let mut remote_seen_ts: HashMap<String, i64> = HashMap::new();

    loop {
      tokio::time::sleep(SYNC_INTERVAL).await;

      let Some(auth_user) = authenticate_user.upgrade() else {
        break;
      };
      let Some(folder_mgr) = folder_manager.upgrade() else {
        break;
      };
      let doc_mgr = document_manager.upgrade();

      let mut session = match load_session(&session_path).await {
        Some(s) => s,
        None => continue,
      };

      if session.uid.is_empty() || session.id_token.is_empty() {
        continue;
      }

      if session.expires_at_ms - now_ms() < 5 * 60 * 1000 && !session.refresh_token.is_empty() {
        if let Err(err) = refresh_id_token(&client, &mut session, &session_path).await {
          warn!("[FirebaseSync] token refresh failed: {}", err);
          continue;
        }
      }

      if let Err(err) = sync_once(
        &client,
        &session,
        &device_id,
        &auth_user,
        &folder_mgr,
        doc_mgr.as_ref(),
        &mut pushed_hashes,
        &mut remote_seen_ts,
      )
      .await
      {
        debug!("[FirebaseSync] sync cycle skipped/error: {}", err);
      }
    }
  });
}

async fn load_session(path: &Path) -> Option<FirebaseSession> {
  let bytes = tokio::fs::read(path).await.ok()?;
  serde_json::from_slice::<FirebaseSession>(&bytes).ok()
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

async fn fetch_all_remote_collabs(
  client: &reqwest::Client,
  session: &FirebaseSession,
) -> Vec<Value> {
  let mut all_docs = Vec::new();
  let mut page_token: Option<String> = None;

  for _ in 0..10 {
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

async fn patch_collab_doc(
  client: &reqwest::Client,
  session: &FirebaseSession,
  object_id: &str,
  collab_type: &str,
  b64: &str,
  device_id: &str,
  workspace_id: &str,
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
      "updatedAt": { "integerValue": now_ms().to_string() },
      "deviceId": { "stringValue": device_id },
      "workspaceId": { "stringValue": workspace_id }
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
  pushed_hashes: &mut HashMap<String, u64>,
  remote_seen_ts: &mut HashMap<String, i64>,
) -> anyhow::Result<()> {
  let uid = auth_user.user_id()?;
  let workspace_id = auth_user.workspace_id()?.to_string();
  let collab_db = auth_user
    .get_collab_db(uid)?
    .upgrade()
    .ok_or_else(|| anyhow::anyhow!("collab_db dropped"))?;

  // 1. Pull remote updates from Firestore (all pages)
  let remote_docs = fetch_all_remote_collabs(client, session).await;
  let mut pending_folder_tree: Option<(i64, Vec<u8>)> = None;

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
    let encoded_b64 = fields
      .get("encodedCollab")
      .and_then(|f| f.get("stringValue"))
      .and_then(|v| v.as_str())
      .unwrap_or("");

    if object_id.is_empty() || encoded_b64.is_empty() || remote_device == device_id {
      continue;
    }
    let prev_ts = *remote_seen_ts.get(object_id).unwrap_or(&0);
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

    // Special Notely Dart-side extras payloads (Writing projects, habits, tasks) are handled in Flutter.
    if object_id.starts_with("__notely_")
      || object_id.starts_with("notely_workspace_")
      || collab_type_str == "NotelyExtras"
    {
      continue;
    }

    // Ignore raw Folder objects whose workspace ID belongs to another device; canonical tree syncs views across workspaces.
    if collab_type_str == "Folder" && object_id != workspace_id {
      remote_seen_ts.insert(object_id.to_string(), remote_updated);
      continue;
    }

    if let Some(dm) = doc_mgr {
      if collab_type_str == "Document" {
        if let Ok(doc_uuid) = Uuid::parse_str(object_id) {
          let _ = dm.apply_remote_doc_state(&doc_uuid, &remote_bytes).await;
        }
      }
    }

    let db_clone = collab_db.clone();
    let ws = workspace_id.clone();
    let oid = object_id.to_string();
    let merged_hash = tokio::task::spawn_blocking(move || {
      merge_remote_collab(&db_clone, uid, &ws, &oid, remote_bytes)
    })
    .await
    .ok()
    .flatten();

    if let Some(h) = merged_hash {
      pushed_hashes.insert(object_id.to_string(), h);
      remote_seen_ts.insert(object_id.to_string(), remote_updated);
    }
  }

  // Apply canonical cross-device folder view tree AFTER document CRDTs are merged on disk.
  if let Some((tree_ts, tree_bytes)) = pending_folder_tree {
    if let Ok(remote_views) = serde_json::from_slice::<Vec<RemoteSyncView>>(&tree_bytes) {
      let _ = folder_mgr.apply_remote_sync_views(remote_views).await;
      remote_seen_ts.insert(FOLDER_TREE_OBJECT_ID.to_string(), tree_ts);
    }
  }

  // 2. Push canonical folder tree if changed
  if let Ok(export_views) = folder_mgr.export_sync_views().await {
    if let Ok(tree_bytes) = serde_json::to_vec(&export_views) {
      let tree_hash = hash_bytes(&tree_bytes);
      if pushed_hashes.get(FOLDER_TREE_OBJECT_ID) != Some(&tree_hash) {
        let b64 = BASE64.encode(&tree_bytes);
        if b64.len() <= 900_000
          && patch_collab_doc(
            client,
            session,
            FOLDER_TREE_OBJECT_ID,
            "FolderTree",
            &b64,
            device_id,
            &workspace_id,
          )
          .await
        {
          pushed_hashes.insert(FOLDER_TREE_OBJECT_ID.to_string(), tree_hash);
        }
      }
    }
  }

  // 3. Collect all local collab objects (workspace views: Documents & Databases) and push changes
  let mut objects: Vec<(String, CollabType)> = Vec::new();
  if let Ok(views) = folder_mgr.get_all_views().await {
    for view in views {
      if view.id == workspace_id {
        continue;
      }
      let collab_type = match view.layout {
        ViewLayout::Document => CollabType::Document,
        ViewLayout::Grid | ViewLayout::Board | ViewLayout::Calendar => CollabType::Database,
        ViewLayout::Chat => continue,
      };
      objects.push((view.id.clone(), collab_type));
    }
  }

  for (object_id, collab_type) in objects {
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
      if pushed_hashes.get(&object_id) == Some(&h) {
        continue;
      }

      let b64 = BASE64.encode(&bytes);
      // Respect Firestore 1 MiB document limit (rules cap encodedCollab at 900 KB)
      if b64.len() > 900_000 {
        continue;
      }

      let ct = format!("{:?}", collab_type);
      if patch_collab_doc(
        client,
        session,
        &object_id,
        &ct,
        &b64,
        device_id,
        &workspace_id,
      )
      .await
      {
        pushed_hashes.insert(object_id, h);
      }
    }
  }

  Ok(())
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
