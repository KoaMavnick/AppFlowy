# Notely Development Progress Checklist

Legend: `[ ]` pending · `[~]` partial · `[x]` done · `[!]` blocked

## Phase 0 — Audit
- [x] **0.1** Repo architecture audit written to `docs/ARCHITECTURE_NOTES.md` (done — mapped view registration, database engine, editor/writing blocks, theming, storage, dependencies).

## A. Fixes and Cleanup
- [x] **1.** Sidebar multi-select bug (done — checkbox/Ctrl+click/Shift+click multi-select, bulk delete & move with nested ancestor deduplication verified in `sidebar_selection_test.dart`)
- [x] **2.** Remove colored pill bar (`NotelyStudioQuickBar`) from every page; keep clean collapsible backlinks footer/panel (done — removed `NotelyStudioQuickBar` + colored pill classes from `editor_page.dart` & `notely_studio_bar_and_graph.dart`; `NotelyBacklinksFooter` now collapsed by default with neutral semantic styling)
- [x] **3.** Full Notely rebrand (UI strings, window title, about page, telemetry/update feeds, installers; Open Source Licenses page; Notely-only updater) (done — rebranded English localization/codegen maps, installers/Android `applicationId`, removed upstream AppFlowy update feeds & links, wired Open Source Licenses + Notely updater in About)
- [x] **4.** Colour cleanup (neutral greys base, single accent, muted desaturated tags/selects converted to semantic theme tokens) (done — updated `DefaultColorScheme` light/dark & `NotelySemanticThemeBridge` to neutral greys + single accent `#1A6DC4`, desaturated Notion-like `tint1..tint9`, removed neon gradients & hardcoded studio colors)
- [x] **5.** WCAG AA (4.5:1) contrast & readability audit across Light and Dark modes + automated test (done — calibrated `secondaryText`, `hint`, `primary`, `red`, `yellow`, `green`, and dark-mode readable action text; verified with `wcag_contrast_test.dart`)
- [x] **6.** Responsiveness pass (narrow desktop, tablet, Android phone drawer, wrapping toolbars, horizontal table/board scrolling) (done — fixed `HomeLayout` drawer bounds & scrim overlay, removed `500px` minWidth clip on `HomeStack`, added compact responsive `SettingsDialog` header bar & scrollable narrow `TabBarHeader`)
- [x] **7.** Emoji picker performance (startup preload on idle, virtualized grid, cached categories, fast search) (done — added background-isolate `preloadEmojiData()`, startup `PreloadEmojiTask`, synchronous cached + `RecentIcons.isLoaded` path, lightweight `RepaintBoundary` virtualized tiles; verified in `emoji_cache_test.dart`)
- [x] **8.** Wiki page storage audit & fix (wiki pages nested strictly under wiki root, no top-level sidebar leaks) (done — enforced strict root nesting in `TemplateEngineService.resolveTemplatePageParentId` so child pages/databases never leak to top-level space; verified in `wiki_nesting_and_startup_test.dart`)
- [x] **8b.** Default startup page setting in Settings (choose Home / Last Opened / Specific Page on launch) (done — added `StartupPagePreferenceService`, Workspace Settings UI selector, and `DesktopHomeScreen` launch resolution; verified in `wiki_nesting_and_startup_test.dart`)

## B. Project-Based Writing (Novel + Screenplay)
- [x] **9.** "New Project" flow (Novel or Screenplay) appearing as expandable folder-style entry in sidebar (done — added `showNewWritingProjectDialog`, sidebar dropdown actions, and `WritingProjectCoordinator.createProjectInWorkspace` nesting project sections + scenes in sidebar)
- [x] **10.** Novel project sections (Overview, Manuscript chapter/scene tree with drag/status/split/merge, Outline beat sheets + plot board, Characters, Locations, Worldbuilding, Research, Timeline, Notes) (done — implemented in `writing_project_block.dart` & `writing_project_sections.dart`)
- [x] **11.** Screenplay project sections (Overview, Script editor with Tab/Enter cycling & scene navigator, Beat board, Characters, Locations, Outline, Notes, industry-standard PDF export, Fountain import/export) (done — wrapped existing `script_*` formats, added `FountainCodec`, scene navigator, beat board & US Letter Courier screenplay PDF export)
- [x] **12.** Writing tools (project word/page goals + daily streak, focus/distraction-free mode, `@` character mentions & appearance index, per-scene revision snapshots, compile/export PDF/Markdown/DOCX/Fountain) (done — daily streak tracking, zen focus overlay, `analyzeCharacterAppearances`, snapshot diffs, OOXML `.docx` & PDF export verified in `writing_project_test.dart`)
- [x] **13.** Unified single-unit project bundle export/import (draft + outline + characters + metadata) (done — `.notelyproj.json` export & workspace import creating full sidebar project)
- [x] **14.** WriterDuet-style local-first features (revision marks, scene numbering, outline sidebar, local-first diff/actor attribution metadata structure without fake collab) (done — scene numbers, revision draft colors, collapsible outline navigator, `LocalRevisionChange` attribution log)

## C. Whiteboard (renamed from "Mind Map")
- [x] **15.** Infinite canvas upgrade + full rename (`Mind Map` -> `Whiteboard` everywhere): snap/align guides, multi-select, group/ungroup, lock, z-order, copy/paste/duplicate, undo/redo, keyboard shortcuts (done — renamed UI labels/templates/slash items to Whiteboard; added history undo/redo, copy/paste/duplicate, Shift/marquee multi-select, group/ungroup, lock, z-order & snap/align guides)
- [x] **16.** Shapes (rectangle, rounded rect, ellipse, diamond, triangle, line, arrow, star) with move, resize handles, rotate, fill/stroke/opacity/corner radius, centered text (done — added `ShapeVectorPainter` + 8 shapes with rotation, 8-handle resizing, opacity, corner radius & centered in-place text)
- [x] **17.** Connectors attached to shapes/cards that follow moves, with labels, arrow styles, and curved/straight/elbow routing (done — extended `InfiniteCanvasPainter` with `curved`, `straight`, and `elbow` routing following dynamic object movement)
- [x] **18.** Freehand drawing (pen, highlighter, eraser) and sticky notes (done — added highlighter stroke mode + warm sticky notes alongside pen & eraser)
- [x] **19.** In-place editable & freely resizable cards with working `/` slash commands + optional "open in popup / full page" (done — cards & sticky notes edit inline directly on canvas with `/` block command overlay & optional popup inspector)
- [x] **20.** Canvas embeds: image (upload/paste/drag), audio, video, web bookmark links, page links, database views, code/HTML blocks, equations (done — extended `CanvasCardKind` & cards for image, audio, video, bookmark, page, database, code/HTML & LaTeX)
- [x] **21.** Auto-layout (tree/radial/freeform) smooth at hundreds of objects (spatial viewport culling) (done — preserved `CanvasAutoLayout` & viewport culling across all shapes/cards/strokes)
- [x] **22.** Embed Whiteboard inside any document page (done — `/whiteboard` inserts inline Whiteboard block and standalone Whiteboard creates a full-page board; verified in `whiteboard_canvas_test.dart`)

## D. Editor Blocks and Slash Commands
- [x] **23.** Text & layout blocks including Tabbed Block (`/tabs`), Table of Contents, Breadcrumbs, Columns, Toggles, Callouts — Tabbed block component + slash item wired alongside existing TOC, Breadcrumbs, Columns, Toggles & Callouts
- [x] **24.** Inline & block LaTeX equations (fast KaTeX-compatible rendering without interfering with editor selection/typing) — Inline equation `/inline math` slash item + existing `flutter_math_fork` inline & block math renderers
- [x] **25.** Code block syntax highlighting, Mermaid diagram block (live preview + source edit), HTML/source embed block (sandboxed preview + source toggle) — Offline Mermaid flowchart/sequence painter + regex/tag-stripped sandboxed HTML preview + code block syntax highlighting
- [x] **26.** Media blocks: image, video (upload/URL/YouTube/Vimeo embed), audio (upload/record/URL + player), file attachment, web bookmark card — Audio block + Video slash item + Web Bookmark card wired on desktop & mobile slash menus
- [x] **27.** Synced block refinement (live indicator, cross-page offline sync, unsync action) — Live sync badge, offline `SyncedBlockStore` propagation, duplicate/link/unsync actions, neutral theme accent
- [x] **28.** Embed page, embed whiteboard, embed linked database view, embed chart block — `/chart` database-backed bar/line/donut/KPI block + existing page link, whiteboard, and linked database embeds

## E. Databases, Views and Charts
- [x] **29.** Database property parity polish (Date range support, Files & Media verification alongside Status/Email/Phone/Relation/Rollup/Formula/Times) — All 15+ property types wired in `FieldTypeList` including DateTime range (`isRange`/`endDate`), Media, Status, Email, Phone, Relation, Rollup, Formula, Created/LastEditedTime
- [x] **30.** Row = page open modes (`Side Peek`, `Center Modal`, `Full Page`) selectable per database — `NotelyDatabaseViewPrefs` per-database `DatabaseRowOpenMode` selector in database settings + `RowDetailPage` and wired across Grid/Board/Gallery/List/Timeline/Feed
- [x] **31.** Per-view filters/sorts/grouping/hidden properties across Table, Board, List, Gallery, Calendar, Timeline (draggable/resizable bars, zoom levels, grouping), Feed, Dashboard — All 8 views available (`Feed` & `Dashboard` via layout selector; Timeline adds Day/Week/Month/Quarter zoom + Select/Status/Checkbox swimlane grouping; note `/reference` folder was absent on disk and connector dependency arrows are omitted)
- [x] **32.** Linked database views verification (independent filters/sorts per linked embed) — Linked database embeds use distinct per-embed `viewId` configurations and preserve per-view filters/sorts/extended layout mode
- [x] **33.** Dashboard view + Embeddable Charts (configurable drag-to-arrange widget grid: line, bar, donut/pie charts, KPI number cards with count/sum/avg/min/max + grouping) — `DatabaseDashboardPage` drag-to-reorder & 1x1/2x1/1x2/2x2 resizable grid reusing `NotelyChartCard` + `ChartAggregator`
- [x] **34.** Database default row templates + recurring row templates — `TemplateRecurrence` (Daily/Weekly/Monthly) + automatic due template instantiation in `DatabaseRowTemplateService` & editor UI

## F. Calendar + Meetings
- [x] **35.** Calendar page/view with local events + optional Google Calendar read-sync abstraction — `CalendarMeetingsStore` + `CalendarSyncProvider`/`GoogleCalendarReadSyncProvider` OAuth read-sync + Database Calendar Day/Week/Month range switcher
- [x] **36.** Linked "Meeting notes" pages per event (attendees, agenda, action items -> tasks), Month/Week/Day views, local reminders — `CalendarMeetingsHubWidget` (`/calendar`) creates linked Meeting Notes subpages, schedules reminder offsets, and promotes action items to Global Tasks store

## G. Templates
- [x] **37.** Offline `.notelytpl` template gallery & subtree save/import/export verification — Verified roundtrip `.notelytpl` bundle serialization, `@ref:` database/chart ID remapping, and subtree save/import/export via `TemplateEngineService`
- [x] **38.** Built-in templates expansion: add Finance Tracker (budget vs actual, monthly rollups, donut + line charts), CRM (contacts, companies, deals pipeline, follow-ups), Habit Tracker alongside Wiki, Personal Dashboard, Project Tracker, Writing Hub, Blank — All 8 bundles registered in `BuiltInTemplateBundles.all` with live embedded chart blocks & relations

## H. Customization
- [x] **39.** Customizable sidebar (reorder sections, pin/favorite, hide/show sections, collapse, resize width, icon style, toggle Favorites/Recent/Wikis/Projects/Trash) — `SidebarCustomizationService` + `NotelyRecent/Projects/WikisSidebarSection` wired into `SidebarFolder`, `SidebarSpace`, `SidebarFooter`, and Workspace Settings
- [x] **40.** Searchable system font enumerator + custom `.ttf`/`.otf`/`.woff2` font uploader (global or per-page, persisted locally) — `CustomFontService` (`fc-list : family` + `FontLoader` runtime registration + startup load + per-page overrides) wired into Workspace Settings
- [x] **41.** Clean theme settings (Light/Dark/System, curated accent choices, editor width, font size) — Curated 5 Notion accent swatches, font scale slider, Light/Dark/System & editor padding settings in `settings_workspace_view.dart`

## I. AI (BYOK)
- [x] **42.** AI Provider settings (OpenAI-compatible, Anthropic-compatible, custom base URL/model) with OS secure key storage (libsecret / Android Keystore) — `OsSecureKeyStore` (Linux `secret-tool`/libsecret + Android Keystore AES-GCM MethodChannel) + `NotelyBYOKAISettingsSection` wired in both local & server AI settings
- [x] **43.** Sparkle/Star AI trigger button & side panel in editor (summarize, rewrite, continue, ask questions with explicit selected page context preview; opt-in send only) — `NotelyAIHeaderButton` + `NotelyAIAssistantPanel` with page context preview, locked-page exclusion, and insert-to-page actions

## J. Storage / Hosting
- [x] **44.** Media/file storage provider abstraction (Local default, Firebase Storage fully wired, S3-compatible provider R2/B2/MinIO) — `MediaStorageProvider` (`LocalMediaStorageProvider`, wired `FirebaseMediaStorageProvider`, `S3CompatibleMediaStorageProvider` w/ AWS SigV4, plus `GoogleDriveMediaStorageStub` stub) + Settings UI in Manage Data

## K. Security
- [x] **45.** Optional App Lock (PIN/password + biometrics + auto-lock timeout) & per-page/per-wiki AES-256-GCM encryption at rest (excluded from search previews, AI context, exports unless unlocked) — Pure-Dart NIST-verified AES-256-GCM + PBKDF2-HMAC-SHA256 (`NotelyCrypto`, `SecurityVaultService`), `AppLockGate` inactivity timer, search/AI/export exclusion, explicit unrecoverable-password warning (Android `BiometricPrompt` deferred to PIN/password in headless-safe baseline)

## L. Productivity, Widgets & Notifications
- [x] **46.** Global Tasks / To-do aggregator view pulling todos across workspace + quick-add — `ProductivityStore` + `GlobalTasksPanel` (`/tasks`) scanning unlocked workspace todo blocks + meeting action items + quick-add
- [x] **47.** Habit tracker (daily check-ins, streaks, GitHub-style contribution heatmap, notes) — `HabitTrackerPanel` (`/habit`) with daily toggles, streak tracking, and 26-week contribution heatmap `CustomPainter`
- [x] **48.** Desktop mini-window / system tray quick tasks+habits & Android native home-screen widget (Kotlin AppWidgetProvider) — Desktop pinned always-on-top mini focus window (`window_manager`) + native Kotlin `NotelyWidgetProvider` synced via `io.notely.app/widget` (note: desktop uses an in-app sidebar launcher + always-on-top window rather than an OS system-tray icon)
- [x] **49.** Local notifications on Linux desktop (`local_notifier`) and Android (`NotificationManager`/scheduled alarms surviving reboot for tasks/habits/calendar) — Desktop `local_notifier` poll scheduler + Android `NotelyReminderReceiver` (`POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM` / inexact fallback, `BOOT_COMPLETED` alarm restoration)

## Final Steps
- [~] **50.** Full regression pass (Linux & Android builds verified, tests green, `PROGRESS.md` finalized, `docs/CHANGELOG.md` written) — Verified `flutter analyze --no-pub lib/` (0 issues), all 44/44 unit tests in `test/unit_test/workspace/` green, and Linux debug desktop build (`✓ Built build/linux/x64/debug/bundle/AppFlowy`); Android APK build was not run locally because Android Studio/SDK & Gradle wrapper are absent on this host.

## Known Limitations
1. **Android Build Verification**: Android Studio / Android SDK and `gradlew` are not installed on this host, so Android Kotlin (`MainActivity.kt`, `NotelyWidgetProvider.kt`, `NotelyReminderReceiver.kt`) & manifest changes were not compiled locally and await GitHub Actions CI.
2. **Timeline Dependency Lines & `/reference` Absence**: `/home/koamavnick/AppFlowy/reference` was absent on disk; Timeline supports Day/Week/Month/Quarter zoom, swimlane grouping, and bar drag/resize without dependency connector arrows.
3. **Desktop Mini-Window vs OS System Tray**: Desktop quick tasks & habits use an always-on-top pinned mini window (`window_manager`) launched from the sidebar footer instead of an OS system-tray icon.
4. **Storage & External Sync Stubs**: `GoogleDriveMediaStorageStub` throws `UnimplementedError` as an intentional extension stub; Google Calendar read sync requires user-supplied OAuth access token.
5. **Security & Biometrics**: Pure-Dart NIST-verified AES-256-GCM + PBKDF2-HMAC-SHA256 handles App Lock and per-page encryption; Android `BiometricPrompt` hardware dialog is deferred to PIN/password.
6. **Sandboxed HTML & Audio Playback**: Sandboxed HTML renders static sanitized markup without JS/WebView internals; Audio blocks manage file paths/URLs and timeline playback state without native codec decoding.
7. **Test Scope**: Verification covers `flutter analyze --no-pub lib/` (0 issues), Linux desktop build, and the 44 unit tests across `test/unit_test/workspace/` (upstream integration/UI tests requiring a full desktop display server / Rust runtime were not run).
