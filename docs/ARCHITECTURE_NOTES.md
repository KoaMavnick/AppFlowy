# Notely Architecture Notes (Phase 0 Audit)

Audit date: 2026-12-18 (branch `feat/notely-polish-sync-writer-sheets`)

## 1. Icon & Title Representation (`ViewPB`, `ViewIconPB`, Studio Blocks)
- **Root cause of raw `{"groupName":...}` text:** `ViewIconPB` stores both type (`Emoji`, `Icon`, `Custom`, `Url`) and payload (`value`). When `ty == ViewIconTypePB.Icon`, `view.icon.value` holds JSON such as `{"groupName":"interface_essential","iconName":"dashboard-3","color":"0xFFFFBA00"}`.
- **Rendering bug:** Over 20 UI widgets read `view.icon.value` directly into `Text(...)` or concatenated strings without inspecting `view.icon.ty` or decoding the JSON icon descriptor. Proper rendering goes through `EmojiIconData.fromViewIconPB(view.icon)` / `RawEmojiIconWidget` / `FlowySvg` in `lib/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart`.
- **Prevention:** Introduce a single shared `NotelyViewIcon` widget and `ViewIconTextSanitizer` helper (which also safely extracts/splits any legacy strings where JSON icon payloads leaked into titles or card/breadcrumb caches).

## 2. Columns Layout & Height Sizing (`SimpleColumnsBlockComponent`, `SimpleColumnBlockComponent`)
- **Current wiring:**
  - `ColumnsBlockComponent` lays out children in a `Row` of `Expanded(flex: ...)` widgets with inter-column drag dividers (`SimpleColumnBlockWidthResizer`, using `SystemMouseCursors.resizeLeftRight`).
  - Each column (`SimpleColumnBlockComponent`) currently stores `max_height_preset` and `max_height_px` (`SimpleColumnBlockKeys`) and wraps children in `ConstrainedBox(maxHeight: ...)` only when `maxHeightPreset != 'none'`.
  - When height is unconstrained (`auto`) AND children wrap inside `Expanded`, narrowing the window causes horizontal compression -> text wrapping -> taller columns; `ColumnsBlockComponent.updateHeightValueNotifier` re-measures `_renderBox?.size.height`.
- **Deterministic height model needed (Items 6 & 7):**
  - Store explicit optional `heightMode` (`auto` | `fixed`, defaulting to existing legacy `maxHeightPreset` behavior when absent for 100% backward compatibility) and `heightPx` (`double?`).
  - When fixed, apply exact constrained `SizedBox(height: fixedHeight)` with internal scrolling (`Scrollbar` + `SingleChildScrollView`) so resizing the window width NEVER alters column height.
  - Add bottom-edge `SimpleColumnBlockHeightResizer` (`SystemMouseCursors.resizeUpDown`, double-click to reset to `auto`, touch long-press-drag support).

## 3. Auth, Cross-Device Sync & Encrypted Page Vault
- **Rust CRDT sync (`firebase_sync.rs`) vs Flutter prefs (`NotelyCloudExtrasSync`):**
  - Main documents, folders (`ViewPB`), and databases sync via AppFlowy's Rust CRDT / Firebase Firestore sync layer (`flowy-folder`, `flowy-document`, `firebase_sync.rs`).
  - Writing projects, habits, and global tasks sync via `NotelyCloudExtrasSync` using Firestore document `notely_workspace_extras_v1`.
- **Why encrypted pages currently don't sync end-to-end (`SecurityVaultService`):**
  - Currently `SecurityVaultService.encryptViewDocument` writes `<appSupportDir>/notely_vault/<viewId>.enc` locally ONLY, stores locked IDs in `SharedPreferences` (`notely_encrypted_view_ids_v1`), and overwrites the live CRDT document with a plaintext stub paragraph (`"🔒 Encrypted page..."`).
  - Consequently, syncing propagates the stub paragraph across devices while `.enc` ciphertext remains trapped on the originating device's disk!
- **Solution implemented (Item 18):**
  - Keep true client-side **AES-256-GCM** encryption (`NotelyCrypto`, PBKDF2-SHA256 on-device key derivation). Passwords and derived keys NEVER leave the device.
  - `SecurityVaultService.exportSyncedVaultState()` packages sealed `.enc` ciphertext envelopes + non-secret metadata (`hideTitle`, optional `passwordHint`, `updatedAtMs`) into `NotelyCloudExtrasSync` (`notely_workspace_extras_v1`).
  - `SecurityVaultService.importSyncedVaultState()` restores ciphertext envelopes to `<vault>/<viewId>.enc` on receiving devices (with timestamped `.enc.bak` backup before overwriting older versions). `ViewPB.name`, icon, and sidebar tree stay unchanged across devices unless `hideTitle` is explicitly toggled ON.
  - **Honest architectural trade-off:** Because content is synced strictly as AES-256-GCM ciphertext, **server-side CRDT conflict merging** and **full-text search of locked page bodies** are intentionally sacrificed (last-writer-wins timestamp resolves envelope updates per view; locked bodies remain redacted from search/AI/exports until unlocked with the password on-device).

## 4. Writing Projects (`lib/plugins/writing/`)
- `WritingProjectBlockWidget`, `NovelStudioEditor`, and `ScreenplayStudioEditor` store data via `WritingProjectStore` (JSON in `SharedPreferences` + Firestore sync via `NotelyCloudExtrasSync`).
- Currently `novel_studio_editor.dart` / `writing_project_block.dart` split chapters/scenes into `ProjectDocument` children and render a pill tab bar (`Overview`, `Manuscript`, ...).
- Rework (Items 19–22) will transition new Novel & Screenplay projects to a single continuous manuscript/script document with heading-derived outline navigation while keeping existing multi-document projects intact and offering a reversible, backed-up `"Merge into one document"` option.

## 5. Navigation, Tabs & Mobile Structure
- Desktop tabs use `TabsBloc` (`workspace/application/tabs/tabs_bloc.dart`) + `TabsManager` / `FlowyTab` (`workspace/presentation/home/tabs/`), currently hidden when `state.pages == 1`. Split panes and per-tab Back/Forward history stacks will extend `TabsBloc` / `PageManager`.
- Mobile navigation uses `MobileBottomNavigationBar`; Spaces home lives in `lib/mobile/presentation/home/`.

## 6. Databases, Timeline, Spreadsheets & Charts
- Databases use `DatabaseController` + `TabBarBloc` (`Grid`, `Board`, `Calendar`, `TimelinePage`, `DatabaseDashboardPage` under `lib/plugins/database/`).
- `TimelinePage` (`lib/plugins/database/timeline/timeline_page.dart`) already exists; needs alignment pass with Notion Timeline target (`Month` scale, red Today marker, clean header controls).
- Dedicated Spreadsheet (`Sheet` view/page type with formula engine, multi-sheet tabs, CSV/XLSX I/O) and `shadcn/ui`-inspired bound Charts will be built as clean, reusable plugins/blocks without external paywalls or proprietary dependencies.
