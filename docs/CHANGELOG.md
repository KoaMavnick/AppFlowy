# Notely Changelog

## Unreleased — Real-Time Multi-Device Sync Engine (`feat/realtime-sync-engine`)

### Real-Time Sync Architecture & Multi-Device Convergence
- **Incremental Cloud Change Log & Single-Doc Watermarks**: Replaced 1.2s full-collection scans with an append-only `users/{uid}/sync_changes` feed, `users/{uid}/sync_meta/head` / `rust_head` single-doc watermarks, cursor-based `runQuery` pulls, and persisted Rust cursor/hash/tombstone tracking (`firebase_sync.rs`).
- **Offline-First Outbox, HLC & Deterministic Merges**: Added `SyncJournal` (atomic writes + `outbox.wal`, timestamped pre-sync backup, `buildDryRunReport`, gzip >4KB & 650KB multi-chunking, exponential backoff with jitter), `HybridLogicalClock`, per-field HLC-LWW, habit date union, device-keyed PN-Counter deltas, and `NotelyConflictCenter` conflict-copy preservation.
- **Rust Core & Database Sync Completeness**: Updated `flowy-document` (`removing_documents`), `flowy-folder` (`changed_parents` on updates + remote delete propagation), and `collab-database`/`flowy-database2` (`WorkspaceDatabase`, `Database`, `DatabaseRow`, row Doc sync) plus per-install UUID `device_id.dart`.
- **Platform Live & Background Sync**: Added Android single-doc `addSnapshotListener`, `WorkManager` periodic fallback, FCM silent wake handler, Doze/battery guidance (`NotelySyncBridge.kt`, `NotelySyncWorker.kt`, `NotelyFirebaseMessagingService.kt`), optional Blaze `notifyPeersOnSyncChange` Cloud Function (`firebase/functions/index.js`), and Linux DBus `StatusNotifierItem` tray + close-to-tray + `Ctrl+Q` flush-before-quit + `notely-sync.service`.
- **Media, Zero-Knowledge Locked Vaults & Security**: Added `MediaSyncQueue` (SHA-256 dedupe, >5MB lazy placeholders, Wi-Fi-only toggle), AES-256-GCM ciphertext-only locked-page vault sync (`security_vault_service.dart`), hardened `firestore.rules` + `storage.rules`, `NotelySyncStatusBadge`, `NotelySyncSettingsView`, `NotelyConflictCenter`, `/docs/SYNC_SETUP.md`, `/docs/SYNC_LIMITS.md`, and `/docs/SYNC_TEST_CHECKLIST.md`.

## Unreleased — Polish, Cross-Device Sync, Writing Rework, Media Capture, Blocks & Sheets/Charts

### Fixes, Visual Polish & Navigation (Items 1–11)
- Fixed raw JSON/icon serialization leaks into view titles across sidebar, breadcrumbs, tabs, headers, search, cards, mentions, favorites, recents, Spaces, and Writing Projects with a one-time idempotent backup-first migration (`NotelyIconTitleSanitizer`).
- Audited and fixed text overflow across cards, buttons, sidebar items, and headers; completed a Notion-like de-AI pass removing step badges, gradients, and glows.
- Added WCAG AA contrast-checked custom hex & preset accent picker (`NotelyCustomAccentStore`) wired through theme tokens.
- Added deterministic column heights (auto vs explicit px independent of viewport width), draggable bottom-edge height resize handles (`double-tap` resets), and responsive mobile single-column stacking with an opt-in keep-side-by-side toggle.
- Added per-pane Back/Forward history (`Alt+Left/Right` and mouse back/forward), draggable/persistent desktop tabs with `Ctrl/Middle-click` open-in-tab and side-by-side Split View, a searchable New Page & Template menu with keyboard navigation, `Ctrl+Q` flush-before-quit, and Android Shake-to-Lock.

### Mobile Home, Shortcuts & Widgets (Items 12–16)
- Moved mobile notifications into Settings and placed Settings on the bottom navigation bar.
- Redesigned mobile Home Space with Recents cards, collapsible Private/Projects/Favourites sections, and Browse templates entry; added dedicated `MobileTodosPage` with inline edit and swipe-to-delete undo.
- Added Android pinned & dynamic launcher shortcuts using rendered page emojis/icons with App Lock–aware deep linking, and restyled the native `SyncTasks` / `Counter` Android widget sync.

### Whiteboard, Synced Security & Writing Projects (Items 17–22)
- Enabled searchable editor slash commands directly in place inside Whiteboard shapes and cards.
- Updated encrypted AES-256-GCM page vaults to sync ciphertext + password hints across devices via key derivation from user passphrase (with explicit zero-knowledge loss warning and exclusion of locked content from search/AI/exports).
- Reworked Writing Projects into a compact Notion-style header, dropdown/menu navigation, properties-style Overview, single continuous Manuscript/Screenplay document with heading-derived outline and reversible multi-doc merge backup, `TimelineView` visual/behavior alignment (zoom bands, drag/resize spans, dependency push, in-world dates), Goals verification, and Notion-style creation dialogs.

### Media Capture & New Blocks (Items 23–28)
- Added `NotelyMediaRecorderService` and updated `/record audio` + `/record video` blocks plus mic quick-record header button beside the AI star, supporting Linux (`arecord`/`parecord`/`ffmpeg`) & Android native channels, live level meter, partial-capture crash manifest, and optional BYOK OpenAI transcription.
- Added `/counter` block (`CounterBlockWidget`) synced two-way with `ProductivityStore.countersNotifier` and a 24-point sparkline.
- Upgraded `/button` (`ActionButtonBlockWidget`) with style variants (`plain`, `outlined`, `filled`), sizes, alignment, draggable horizontal width resize, step reordering, and live workflow actions.
- Upgraded `/card` (`NotelyCardBlockWidget`) with free width/height/diagonal resize handles, narrow-width overflow protection, live embeds (`page_properties`, `database_view`, `counter`, `todo_list`, `button`), and `@ref` template target ID remapping.
- Fixed New-Page starter & template picking to replace the opened untitled page in place (no duplicate sibling pages) and dismiss the starter bar synchronously.

### Spreadsheets, Charts & Templates (Items 29–31)
- Added `NotelySheetDocument` / `SheetBlockWidget` (`/sheet` page & inline block) with multi-tabs, frozen headers, column/row resize handles, drag range selection, sorting/filtering, 35+ spreadsheet formulas with `$` anchors & fill-down, CSV/TSV copy/paste, and `.xlsx` import/export.
- Styled `NotelyChartCard` (`bar`, `line`, `area`, `donut`, `scatter`, `kpi`) with minimal shadcn/ui aesthetics, interactive hover/tap tooltips, live `NotelySheetRegistry` range bindings, and free W+H resize with aspect lock.
- Extended `TemplateEngineService` / `TemplateIdRemapper` for `@ref:` Sheet & bound Chart ID round-trips and added the `Budget Sheet & Charts` built-in template bundle.

## Unreleased — Column Isolation, Notion Cards, User Templates & Lock Privacy Polish
- **Column Editing Isolation & Controls**: Isolated cursor & edit commands per `simple_column` so Backspace, Delete, Tab/Shift+Tab, Select All, cross-column cut/delete, and Undo/Redo never spill across columns; deleting the last block preserves an empty paragraph. Added subtle hover/focus column borders, drag/resize handles, per-column Max Height scrolling, and equal-width reset (`none` default preserves existing layouts).
- **Fast To-dos & Habits**: Added inline Enter/Esc editing, schedule/repeat/reminder popovers, hover/swipe Delete with 6-second Undo restore (offering Delete vs Archive when habits have history), Shift/Ctrl/long-press multi-select bulk actions, desktop keyboard shortcuts, optional Max Height & `compact`/`comfortable` list density (`comfortable` + `none` defaults preserve existing views), and desktop mini-window parity.
- **Notion-Style Cards & Card Groups**: Added `/card` and `/cardgroup` blocks with icon/emoji/cover/description, searchable `Link to` picker (page, database, whiteboard, writing-project document, web URL, or file) with live rename sync and missing-target indicators, sidebar drag-to-card creation, and bidirectional inline Page Mention `<->` Card conversion.
- **User Templates & Template Edit Mode**: Extended templates with page cover capture, optional *"Include database sample rows"* toggle, `"Save blocks as template"` from block menus and selection toolbar, Template Manager in Gallery & Settings with My Templates vs Built-in sections + `.json` backup/restore, dedicated **Template Edit Mode** banner (editing a template never mutates previously created pages), and `{{date}}` / `{{time}}` / `{{title}}` placeholder substitution.
- **Locked Pages Preserve Title, Icon & Sidebar Position**: Replaced destructive `createOrphanView` overwrites on lock/unlock with in-place `TransactionAdapter` block replacement so locked pages retain their exact title, icon, and sidebar order. Added a default-OFF *"Hide title when locked"* option, non-intrusive sidebar lock badges, inline Document unlock/legacy-rename banners, and locked-content search exclusion with unhidden title search support.

## Previous Release — Offline-First Workspace Foundation

### Highlights & Cleanup (Section A)
- **Notely Rebrand & Neutral Notion-Inspired Palette**: Replaced upstream AppFlowy UI strings, update URLs, installer names, Android `applicationId` (`io.notely.app`), and desktop notifier branding with **Notely**. Added Open Source Licenses access in Settings -> About and removed telemetry/upstream appcast dialogs.
- **WCAG AA Contrast & Palette Discipline**: Recalibrated `DefaultColorScheme.light` and `DefaultColorScheme.dark` + `NotelySemanticThemeBridge` to neutral greys with a single `#1A6DC4` primary accent and desaturated tags verified to pass WCAG AA (4.5:1) contrast.
- **Sidebar & Navigation Fixes**: Fixed multi-select (checkbox, Ctrl/Cmd+Click, Shift+Click) with nested-ancestor deduplication for bulk delete and move; removed the colored pill row (`NotelyStudioQuickBar`) from pages while keeping a clean collapsible backlinks footer; enforced strict wiki nesting under wiki root; added **Startup Page** configuration (`Home`, `Last Opened`, or `Specific Page`) in Workspace Settings.
- **Responsiveness & Fast Emoji Picker**: Fixed narrow desktop / mobile drawer layout & header wrapping, and added background-isolate emoji caching (`preloadEmojiData`) + startup preload for instant opening.

### Project-Based Writing (Section B)
- **Novel & Screenplay Projects**: Added a project-based writing workflow (`New Novel Project...` / `New Screenplay Project...`) appearing cleanly in the sidebar as expandable projects wrapping Notely's native `script_*` and `novel_*` editor formats.
- **Studio Sections & Export**: Overview (logline, synopsis, word goal), Manuscript / Script scene tree (drag-reorder, split/merge, scene numbers, revision colors, beat sheets/outline templates), Characters & `@` character appearance scanner, Locations, Worldbuilding, Research, Timeline, snapshots + diffs, Zen focus mode, daily writing streak tracking, Fountain import/export, US Letter Courier screenplay PDF export, OOXML `.docx`, Markdown, and single-unit `.notelyproj.json` project bundle export/import.

### Whiteboard (Section C)
- **Infinite Canvas (`Mind Map` -> `Whiteboard`)**: Renamed everywhere to **Whiteboard**. Added pan/zoom minimap, snap/align guides, multi-select, group/ungroup, lock, z-order, copy/paste/duplicate, undo/redo, 8 geometric shapes with rotation & corner radius handles, curved/straight/elbow dynamic connectors, highlighter & pen strokes, sticky notes, inline-editable cards with working `/` slash commands, media/page/database/code/equation embeds, auto-layout, and viewport culling. Supports both standalone Whiteboard notes and inline `/whiteboard` embeds.

### Editor Blocks & Slash Commands (Section D)
- Added `/tabs` **Tabbed Block**, `/mermaid` **Mermaid Flowchart/Sequence Block** (offline live painter + source toggle), `/html` **Sandboxed HTML Embed** (strips scripts/event handlers/`javascript:` URIs), `/audio` **Audio Block**, `/video` **Video Embed**, `/bookmark` **Web Bookmark Card**, `/inline math` **Inline LaTeX Equation**, and `/chart` **Embeddable Chart / KPI Block**, alongside synced block offline synchronization polish.

### Databases, Views & Charts (Section E)
- Added **Feed View** and **Dashboard View** (2-column drag-to-reorder & resizable 1x1 / 2x1 / 1x2 / 2x2 grid of Bar, Line, Donut/Pie, and KPI widgets with Count/Sum/Avg/Min/Max aggregations).
- Added **Per-Database Row Open Mode** (`Side peek`, `Centered modal`, `Full page`) in database settings and row detail chrome.
- Enhanced **Timeline View** with `Day` zoom scale (`Day / Week / Month / Quarter`) and Select/Status/Checkbox swimlane grouping.
- Added **Recurring Database Row Templates** (`Daily / Weekly / Monthly`) automatically instantiating due rows offline.

### Calendar, Meetings & Templates (Sections F & G)
- Added **Calendar & Meetings Hub** (`/calendar`) supporting Month/Week/Day views, local event persistence, optional Google Calendar OAuth read-sync provider abstraction, reminder offsets, linked **Meeting Notes** subpages pre-filled from templates, and one-click action-item promotion to Global Tasks; also added Month/Week/Day switcher to Database Calendar views.
- Expanded offline `.notelytpl` built-in templates to all 8 bundles: **Wiki**, **Personal Dashboard**, **Project Tracker**, **Finance Tracker** (with embedded Donut + Line charts), **Personal & Client CRM** (with Kanban pipeline + KPI/Bar charts + Contact relations), **Habit Tracker**, **Writing Hub**, and **Blank Page**.

### Customization, BYOK AI, Storage, Security & Productivity (Sections H–L)
- **Customization**: Customizable sidebar (toggle Favorites, Recent, Writing Projects, Wikis, Workspace Pages, Trash; reorder sections; icon style selector), searchable system font enumerator (`fc-list` + curated fallbacks), persistent `.ttf`/`.otf`/`.woff2` custom font uploader + per-page font overrides, curated 5 Notion accent colors, and UI/editor font scale slider.
- **Bring Your Own AI Key (BYOK)**: OpenAI-compatible, Anthropic-compatible, and custom base URL/Ollama support with API keys stored exclusively in OS secure storage (`libsecret` via `secret-tool` on Linux, `AndroidKeyStore` AES-GCM on Android). Added header Sparkle button & slide-over AI side panel showing the exact selected/attached page context preview prior to explicit send.
- **Storage Providers**: Pluggable `MediaStorageProvider` supporting **Local Filesystem** (default), **Firebase Storage** REST v0 (`notely-9b175.firebasestorage.app`), **S3-compatible** (Cloudflare R2, Backblaze B2, MinIO via AWS SigV4), and an extensible **Google Drive** stub interface.
- **Security**: Pure-Dart NIST-verified AES-256-GCM + PBKDF2-HMAC-SHA256 App Lock (PIN/password + inactivity timer) and per-page encryption at rest excluding locked pages from search previews, AI context, and template exports unless unlocked.
- **Productivity, Widgets & Reminders**: Workspace-wide **Global Tasks** aggregator (`/tasks`), **Habit Tracker** (`/habit`) with daily streaks and GitHub-style contribution heatmap, Desktop pinned always-on-top mini focus window + `local_notifier` reminders, Android native `NotelyWidgetProvider` home-screen widget, and `NotelyReminderReceiver` reboot-resilient scheduled alarms.
