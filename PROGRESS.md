# Notely Polish, Sync, Writer, Media, Blocks & Sheets Progress

Branch: `feat/notely-polish-sync-writer-sheets`

- [x] **0. Phase 0 Audit** (`done`): Audited icon/name serialization (`view.icon.value` / `ViewIconPB`), column width/height sizing (`SimpleColumnBlockComponent`, `SimpleColumnsBlockComponent`), encrypted vault vs Firestore CRDT sync (`SecurityVaultService` vs `NotelyCloudExtrasSync` + `firebase_sync.rs`), writing projects (`WritingProjectBlockWidget`, `NovelStudioEditor`, `ScreenplayStudioEditor`), tabs/navigation (`TabsManager`, `FlowyTab`), and database views/timeline (`timeline_page.dart`, `database_dashboard_page.dart`); wrote findings to `/docs/ARCHITECTURE_NOTES.md`.

## Priority Fixes First (1, 6, 7)

- [x] **1. Icon + name rendering bug** (`done`): Added `NotelyViewIcon`, `NotelyViewIconHelper`, and `NotelyIconTitleMigration` (with timestamped backup) so serialized `{"groupName":...}` icon JSON renders via `RawEmojiIconWidget` and never leaks into titles across mobile home, sidebar sections/bulk bar, breadcrumbs, studio bar/linker, cards, templates, and view names; verified with 14 passing tests.
- [x] **6. Column height bug (deterministic height model)** (`done`): Added `ColumnHeightSpec` (`height_mode: auto|fixed`, `height_px`) using fixed `SizedBox` viewport constraints so column height stays invariant across window widths and scrolls internally; verified with narrow vs wide widget tests (`column_isolation_test.dart`).
- [x] **7. Resize column HEIGHT handle** (`done`): Added `SimpleColumnBlockHeightResizer` at column bottom edge with `SystemMouseCursors.resizeUpDown`, live drag resize (`100–1400 px`), double-tap/click reset to `auto`, and touch long-press-drag support; 12/12 tests pass.

## A. Bugs and Polish (2-4)

- [x] **2. Text overflow audit** (`done`): Added `Expanded`/`Flexible`, `maxLines`, `TextOverflow.ellipsis`, `isExpanded: true` on dropdowns, and hover tooltips across sidebar sections, cards, action buttons, and template gallery starter pills/preview rows.
- [x] **3. De-AI pass** (`done`): Removed rounded `"1 step"` badge inside `ActionButtonBlockWidget`, removed gradients/glow shadows/pill radius from `VisualWikiBoardBlock`, `FlowyGradientButton`, and starter pills in favor of neutral 6px/8px borders.
- [x] **4. Accent colour settings** (`done`): Added WCAG AA contrast verification/auto-adjustment (`ensureWcagAaAccent`), custom `#RRGGBB` input + curated swatches in Desktop & Mobile Appearance Settings, and live `AppearanceSettingsCubit.setAccentColor` / startup `appTheme` wiring (`custom_theme_accent_test.dart`: 3/3 pass).

## B. Columns and Layout (5)

- [x] **5. Mobile responsiveness (columns + full mobile audit)** (`done`): Added configurable mobile `stack_breakpoint` (`480/560/640 px`) and per-block `keep_side_by_side` horizontal scroll toggle on `ColumnsBlockComponent`, enlarged touch targets (`>=44px` on buttons/resizers), and stacked narrow `TemplateGalleryDialog` layout; `column_isolation_test.dart` 13/13 pass.

## C. Navigation (8-11)

- [x] **8. Back/forward navigation history** (`done`): Added per-tab & per-split-pane `PageNavigationHistory` on `PageNotifier`, Back/Forward buttons in both `FlowyNavigation` and `HomeSecondaryTopBar`, `Alt+Left`/`Alt+Right` shortcuts (`hotkeys.dart`), and desktop mouse side-button navigation (`page_history_test.dart` 2/2 pass).
- [x] **9. Tabs and split view on desktop** (`done`): Added `Ctrl+click` / middle-click open in new tab, middle-click close tab, drag-to-reorder `TabsManager` + `TabSessionCodec` persistence/restore on startup, `"Open in split view"` from sidebar/tab menus with `280px` min draggable divider, and mobile recent page switcher (`tabs_reorder_persist_test.dart` 2/2 pass).
- [x] **10. Searchable "New page" dropdown** (`done`): Replaced static popup menu with `SearchableNewPageMenu` popover containing autofocus search field, live category/template filtering, and `ArrowUp`/`ArrowDown`/`Enter`/`Escape` navigation (`searchable_new_page_menu_test.dart` passes).
- [x] **11. Ctrl+Q quit & Android "Shake to lock"** (`done`): Added desktop `Ctrl+Q`/`Cmd+Q` flush+quit (`flushAndQuitNotely` in `hotkeys.dart`) and Android native accelerometer `ShakeToLockService` + Kotlin sensor/background channels (`MainActivity.kt`), sensitivity slider in `NotelySecuritySettingsSection` & mobile settings (`shake_to_lock_test.dart` 3/3 pass).

## D. Mobile Home and Shortcuts (12-16)

- [x] **12. Mobile bottom nav: Notifications -> Settings** (`done`): Replaced 4th bottom navigation tab with Settings (`Icons.settings_outlined` -> `mobileSettingsTabRoute`) and added Notifications & Reminders Inbox entries inside `NotificationsSettingGroup` and `MobileHomePageHeader` (`bottom_nav_settings_test.dart` 2/2 pass).
- [x] **13. Mobile Spaces/Home page**: (`done`) Rebuilt mobile Home Spaces with Recents card carousel, collapsible Private/Favorites/Projects dropdown sections, and Browse templates row (`home_space_layout_test.dart` 1/1 pass).
- [x] **14. Dedicated mobile To-do view**: (`done`) Built `MobileTodosPage` (`/mobile_todos`) wired into Home Space & GoRouter with All/Today/Upcoming/By List filters, inline quick-add, tap complete, inline edit, and swipe-to-delete + Undo (`mobile_todos_page_test.dart` 1/1 pass).
- [x] **15. Android pinned home-screen shortcuts**: (`done` — Kotlin `ShortcutManager` runtime unverified on Linux) Added `NotelyAndroidShortcutService` (`notely_android_shortcuts.dart`), `MainActivity.kt` `io.notely.app/shortcuts` (`pinShortcut` bitmap emoji/initial badge, usage-ranked `updateDynamicShortcuts`, cold/warm `notely://open/...` deep links), `"Add to home screen"` in page & To-Dos menus, and App Lock unlock queueing (`android_shortcuts_deeplink_test.dart` 2/2 pass).
- [x] **16. Verify/extend interactive Android home-screen widgets**: (`done` — Android AppWidget runtime unverified on Linux) Added `NotelyCounterItem` snapshot sync & pending increment drain in `ProductivityStore` and restyled `NotelyWidgetProvider.kt` + `widget_notely_tasks.xml` (`notely_widget_bg`, light/night colors, tap-to-complete tasks/habits & tap-to-increment counter badge) (`widget_snapshot_sync_test.dart` 1/1 pass).

## E. Whiteboard (17)

- [x] **17. Slash commands inside Whiteboard shapes & cards**: (`done`) Added overlay-anchored searchable `kWhiteboardSlashCommands` (mirroring all main editor block types with keyboard navigation & no popups) inside both `CanvasCardKind.shape` in-place text fields and `CanvasNodeCard` note/sticky bodies (`whiteboard_slash_commands_test.dart` 2/2 pass).

## F. Locking and Sync (18)

- [x] **18. Cross-device synced page protection**: (`done`) Kept true client-side AES-256-GCM encryption (`NotelyCrypto`), synced `.enc` ciphertext envelopes + optional unencrypted hint/timestamps via `NotelyCloudExtrasSync` (`exportSyncedVaultState` / `importSyncedVaultState` with timestamped `.enc.bak` backups), preserved title/icon/sidebar position, documented trade-offs in `docs/ARCHITECTURE_NOTES.md`, and added lock -> sync -> unlock test (`vault_cross_device_sync_test.dart` 1/1 pass).

## G. Writing Projects Rework (19-22)

- [x] **19. Writing Project UI restructure**: (`done`) Replaced horizontal `ChoiceChip` pill strip & heavy boxed stats/inputs with Notion-style compact header, dropdown/mobile-sheet section menu, borderless property-row Overview, and single `...` menu (`writing_project_notion_ui_test.dart` 1/1 pass).
- [x] **20. Single continuous Manuscript document**: (`done`) Starter novel projects open as one continuous Manuscript with `# Chapter` / `## Scene` / `* * *` headings; `NovelStudioEditor` generates live jump/reorder outline (`ManuscriptHeadingParser`) without splitting docs; legacy split projects keep untouched with optional, backed-up, reversible `"Merge into one document"` (`single_manuscript_and_merge_test.dart` 3/3 pass).
- [x] **21. Writing progress, goals, streaks & continuous Script**: (`done`) Verified net-new word/page progress & streaks over continuous manuscript & screenplay docs (no `PRO` badges) and aligned `TimelinePage` to `/reference/timeline-notion.png` (collapsed side table toggle `>>`, red Today badge & line, neutral card bars, clean axis ticks) (`writing_goals_and_timeline_test.dart` 2/2 pass).
- [x] **22. Unified Notion-like dialog & project styling**: (`done`) Simplified `AddDocumentDialog` & `NewWritingProjectDialog` to neutral borders, 8/10px corners, scrollable details pane with zero vertical overflow (`writing_project_notion_ui_test.dart` 2/2 pass).

## H. Media Capture (23-24)

- [x] **23. In-app Audio recording (`/record audio` + mic button)**: (`done` - widget/mock tested; native runtime unverified in CI) Implemented `NotelyMediaRecorderService` (Android `MediaRecorder`/`MediaPlayer` via `io.notely.app/media_capture` with `RECORD_AUDIO` permission, Linux `arecord`/`parecord`/`ffmpeg` + `ffplay`/`paplay`/`aplay`), start/pause/resume/stop + live PCM/amplitude level meter in `AudioBlockWidget`, `/record audio` slash item, `NotelyRecordMicHeaderButton` beside AI button, interruption partial-save manifest (`notely_recordings_manifest_v1` synced via `NotelyCloudExtrasSync`), and optional BYOK `"Transcribe"` (`media_capture_blocks_test.dart` 4/4 pass).
- [x] **24. In-app Video recording (`/record video`)**: (`done` - widget/mock tested; hardware camera unverified in CI) Built `NotelyVideoBlockComponentBuilder` / `NotelyVideoBlockWidget` replacing link-preview stub on `VideoBlockKeys.type` (keeping HTTP URL backward compat), Linux `/dev/video*` fragmented MP4 capture & Android `ACTION_VIDEO_CAPTURE` intent via `NotelyMediaRecorderService`, `/record video` slash menu item (desktop + mobile), clean permission/missing-hardware error banner, lifecycle interruption partial-save safety, and optional BYOK `"Transcribe"` (`media_capture_blocks_test.dart` 6/6 pass).

## I. Blocks: Counter, Buttons, Cards, Templates (25-28)

- [x] **25. Counter block (`/counter`)**: (`done`) Built `CounterBlockComponentBuilder` / `CounterBlockWidget` (`notely_counter`) with inline editable label, clickable direct numeric input, `+/-`, Reset to `0`, configurable `step`/`min`/`max`, 24-point history sparkline (`_CounterSparklinePainter`), narrow-column safety, `/counter` slash menu (desktop + mobile), and live two-way sync with `ProductivityStore.countersNotifier` (`notely_counters_v1` / Android widgets) (`counter_block_test.dart` 2/2 + `widget_snapshot_sync_test.dart` 1/1 pass).
- [x] **26. Button block (`/button`)**: (`done` - FFI DB/template steps not exercised in pure-Dart tests) Extended `ActionButtonBlockWidget` with `variant` (`plain`/`outlined`/`filled` contrast-safe), `size` (`compact`/`medium`/`large`), `alignment` (`left`/`center`/`right`), draggable `width_px` resize handle (`resizeColumn` + double-click reset), step reorder controls, and ordered actions (`openUrl`, `editDbRow`, `createFromTemplate`, `incrementCounter`, `resetCounter`, `toggleTodo`, `showNotification`, `copyText`, plus existing steps) (`action_button_workflow_test.dart` 2/2 + `phase2_editor_blocks_test.dart` 5/5 pass).
- [x] **27. Cards upgrade**: (`done` - live FFI DB view preview uses Rust DB backend in runtime, unmocked in pure-Dart tests) Added free width/height/diagonal resize handles (`resizeColumn`/`resizeRow`/`resizeUpLeftDownRight`, double-tap resets to auto) + internal scroll when height-capped on `NotelyCardBlockWidget`, live embedded modes (`page_properties`, `database_view`, `counter`, `todo_list`, `button`), template `@ref:` target ID remapping in `TemplateEngineService`/`TemplateIdRemapper`, and narrow-width `Wrap` overflow fix (`notely_card_upgrade_test.dart` 3/3 pass).
- [x] **28. Template starter flow fix**: (`done` - FFI DB child creation during live page apply uses `instantiateBundle` in runtime) Added `TemplateEngineService.applyRootNodesInPlace`, `TemplateIdRemapper(..., refOverrides:)`, `instantiateTemplateInPlace`, and `NotelyPageTemplates.applyKindInPlace` so picking any starter/template applies **in place** into the opened untitled page without creating duplicates; `editor_page.dart` now gates `NewPageStarterBar` on `isUntitledStarterTitle` + blank doc and hides synchronously on pick or typing (`template_starter_in_place_test.dart` 3/3 pass).

## J. Spreadsheets and Charts (29-31)

- [x] **29. Proper Spreadsheet Sheet view/type**: (`done` - `.xlsx` preserves formulas/values/tabs without cell styles/pivot tables) Added `NotelySheetDocument`/`NotelySheetTab`, `SpreadsheetFormulaEngine` (35+ functions: `SUM`, `AVERAGE`, `MIN`, `MAX`, `COUNT`, `COUNTA`, `IF`, `VLOOKUP`, `HLOOKUP`, `XLOOKUP`, `INDEX`, `MATCH`, `SUMIF`, `COUNTIF`, `ROUND`, date/text fns; `$` anchors + fill-down; cross-tab refs; `#CYCLE!`/`#DIV/0!`), `SpreadsheetIo` (CSV/TSV copy/paste + pure-Dart `.xlsx` ZIP/XML), and `SheetBlockWidget` (frozen headers, drag resize col/row handles, range select, sort/filter, multi-tabs, `NotelyPageKind.sheet` + `/sheet`) (`spreadsheet_engine_and_ui_test.dart` 5/5 pass).
- [x] **30. `shadcn/ui`-styled Charts**: (`done` - live FFI DB loading runs via `ChartAggregator.loadFromDatabase` in runtime) Upgraded `ChartWidgetConfig` & `NotelyChartCard` with `bar`, `line`, `area`, `donut`, `scatter`, and `kpi` modes, minimal horizontal gridlines, Y-axis ticks, muted accent+slate palette, interactive hover/tap tooltips, live `NotelySheetRegistry` range binding (`ChartDataSource.sheet`), free W/H/diagonal resize handles with optional `lockAspectRatio`, and compact mobile Donut legend wrap (`chart_shadcn_and_sheet_binding_test.dart` 3/3 pass).
- [x] **31. Sheet & Chart templates**: (`done`) Updated `TemplateIdRemapper` & `TemplateEngineService.exportViewSubtreeAsBundle` to capture and remap `notely_sheet` IDs (`@ref:` & fresh `sheet_<uuid>`) and bound `notely_chart.sheetId` references cleanly while publishing instantiated sheets to `NotelySheetRegistry`; added built-in `BuiltInTemplateBundles.financeSpreadsheet` (`Budget Sheet & Charts` with live Bar & Donut charts) (`sheet_and_chart_templates_test.dart` 2/2 + `chart_shadcn_and_sheet_binding_test.dart` 3/3 pass).

## K. Final Verification (32)

- [x] **32. Full test & build verification**: `done` — `flutter analyze --no-pub lib` + 8 test directories reported **0 issues** (`ran in 108.3s`); all **23** Notely unit/widget test paths passed (**102/102** before test-lint cleanup, plus **19/19** re-run on the 3 edited lint-cleaned test files, and **0** Rust edits on branch). See **Known Limitations** below for checks not executed locally (`cargo check` killed after ~7m inside `librocksdb-sys` C++ build; full Linux/Android native builds run on GitHub Actions).

## Known Limitations & Honest Verification Scope

- **Rust workspace (`frontend/rust-lib`)**: `git diff --stat main -- frontend/rust-lib` is empty (zero Rust changes on this branch). Local `cargo check --workspace` stalled inside `librocksdb-sys` C++ compilation (~7m) and was stopped; full Rust & FFI compilation runs in GitHub Actions CI.
- **Native desktop & Android binary builds**: Android SDK (`~/Android/Sdk`) and prebuilt `jniLibs` / C++ FFI bundles are not configured in this headless container, so `flutter build apk --debug` and `flutter build linux --debug` were not built locally and rely on GitHub Actions workflows.
- **Runtime / hardware paths tested via mocks/unit contracts only**:
  - Android `MediaRecorder` / `ACTION_VIDEO_CAPTURE` / `ShortcutManagerCompat` / `AppWidget` (`SyncTasksWidgetProvider`) / biometric & accelerometer shake-to-lock channels.
  - Linux `arecord` / `parecord` / `ffmpeg` / `v4l2` / `xdotool` subprocess capture & playback binaries.
  - OpenAI-compatible BYOK `/audio/transcriptions` network uploads (verified mock HTTP serialization only; offline-first when unconfigured).
  - Live FFI database child-page instantiation & live DB query aggregation inside `testWidgets` (tested with pure-Dart fallback/registry stores & `NotelySheetRegistry`).
  - `.xlsx` export writes standard OOXML sheets, inline strings, shared strings, cached values, and formulas via `archive` + `xml`; cell visual styling, charts-inside-xlsx XML, and pivot tables are not emitted.
