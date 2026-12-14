# Notely Architecture Notes (Phase 0 Audit)

> Target platforms: Linux Desktop (primary) + Android (secondary). Offline-first.
> Reference directory note: `/reference` does not currently exist in the workspace (note when designing Timeline / views; follow existing Notion-like Charcoal UI conventions).

## 1. Views, Pages & Plugins Registration
- **Folder & View tree:** Rust `flowy-folder` (`collab-folder`) persists hierarchical `ViewPB` items (`Document`, `Grid`, `Board`, `Calendar`, plus `meta`/`extra` JSON and `database_layout` overrides for `Gallery = 3`, `List_ = 4`, `Timeline = 5`).
- **Tabs & Routing:** `TabsBloc` (`lib/workspace/application/tabs/tabs_bloc.dart`) wraps views in `Plugin` instances via `makePlugin(...)` (`lib/startup/plugin/plugin.dart`). Startup opening is resolved in `DesktopHomeScreen` (`FolderEventGetCurrentWorkspaceSetting`) and `HomeStack` / `TabsBloc`.
- **Wiki nesting:** Child pages/databases created inside a Wiki parent view have `parentViewId = wikiView.id`. Must audit any template instantiation or Quick-Add path to guarantee children attach to the Wiki root rather than Space/Workspace top level.

## 2. Database Engine
- **Rust core (`rust-lib/flowy-database2` + vendored `rust-lib/vendor/collab-database`):**
  - Property types: `RichText`, `Number`, `DateTime`, `SingleSelect`, `MultiSelect`, `Checkbox`, `URL`, `Checklist`, `LastEditedTime`, `CreatedTime`, `Relation` (with two-way sync), `Media`, `Summary`, `Translate`, `Status` (15), `Email` (16), `Phone` (17), `Rollup` (18), `Formula` (19).
  - Views: `Grid` (Table), `Board`, `Calendar`, `Gallery`, `List`, `Timeline`, with per-view filters, sorts, groups, hidden properties, row peek mode (`Center`, `Side Peek`, `Full Page`), and `DatabaseRowTemplateService` (offline `SharedPreferences` row templates).
  - Gaps remaining in Section E: Date Range toggle/render, `Feed` view, `Dashboard` view (widget grid + charts: bar, line, donut/pie, KPI number cards), recurring database templates, Timeline polish (zoom levels, dependencies).

## 3. Editor Blocks, Slash Menu & Custom Writing Formats
- **Block system (`appflowy_editor`):** Custom blocks register in `customBlockComponentBuilderMap` (`lib/plugins/document/presentation/editor_configuration.dart`), export via `plugins.dart`, and advertise in `_defaultSlashMenuItems` (`slash_menu_items_builder.dart`).
- **Custom Notely Writing Formats (`lib/plugins/document/presentation/editor_plugins/notely_studio/notely_writing_formats.dart`):**
  - **Screenplay (`script_*`):** `script_title`, `script_scene`, `script_action`, `script_character`, `script_parenthetical`, `script_dialogue`, `script_transition` with Tab/Enter cycling.
  - **Novel / Fiction (`novel_*`):** `novel_title`, `novel_chapter`, `novel_body`, `novel_break`.
  - **Issue to fix (Item #2):** `NotelyStudioQuickBar` injects a colored pill row at the top of EVERY `DocumentPage` (`editor_page.dart`). Needs full removal while preserving backlinks in a clean collapsible footer/drawer.
- **Whiteboard / Canvas (`mind_map_canvas_block.dart` + `infinite_canvas/`):** Needs rename `Mind Map` → `Whiteboard`, true shape objects, in-place block editing inside cards with slash commands, embeddable audio/video/bookmarks, snap/align guides, grouping/z-order, undo/redo.

## 4. Theming & UI Chrome
- Dual bridge unified by `NotelySemanticThemeBridge` (`semantic_theme_bridge.dart`):
  - `FlowyColorScheme` (`packages/flowy_infra/lib/colorscheme/default_colorscheme.dart`) + `DesktopAppearance` / `MobileAppearance` (`AFThemeExtension`).
  - `AppFlowyThemeData` (`packages/appflowy_ui`).
- Still need strict colour desaturation (neutral grays + single restrained Notion-style accent + muted select pills), WCAG AA (>= 4.5:1) contrast pass across light & dark modes, and responsive phone/tablet/narrow-desktop layouts.

## 5. Storage, AI, Security & Platform Native Capabilities
- **Local storage:** SQLite/Collab via Rust FFI + `KeyValueStorage` (`SharedPreferences`) for Flutter preferences.
- **Cached lockfile assets:** `pdf`, `crypto`, `http`, `local_notifier`, `flutter_math_fork`, `table_calendar`, `file_picker` are already in `pubspec.lock`; `aes-gcm` & `sha2` exist in `rust-lib/Cargo.lock`.
- **Cloud/AI/Native abstractions:**
  - `AppFlowyAIService` currently targets AppFlowy Cloud; replace/extend with user BYOK OpenAI-compatible & Anthropic-compatible providers backed by OS secure storage (`libsecret` / Android Keystore channel).
  - Storage provider interface: Local (default), Firebase Storage (wired), S3-compatible (R2/MinIO/B2).
  - Notifications & Widgets: `local_notifier` on Linux + native Kotlin `AppWidgetProvider` / `AlarmManager` / `NotificationManager` channels on Android.
