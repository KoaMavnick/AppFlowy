# Notely Architecture Notes — Phase 0 Audit

Target platforms: **Linux Desktop (primary)** and **Android (secondary)**. Offline-first (`Local` SQLite/Collab via Rust + local preferences).
Reference directory audit: `/home/koamavnick/AppFlowy/reference` (and `/reference`) do **not** exist on disk; Part 2 structural designs follow the prompt specifications and existing Notely UI conventions/theme tokens.

## 1. Authentication Wiring
- **Auth selector (`lib/env/cloud_env.dart`, `lib/startup/deps_resolver.dart`):**
  - `getAuthenticatorType()` defaults to `AuthenticatorType.firebase` when `KVKeys.kCloudType` is unset outside unit tests.
  - `DependencyResolver._resolveUserDeps()` binds `AuthService` -> `FirebaseAuthService` (`lib/user/application/auth/firebase_auth_service.dart`).
  - `InitRustSDKTask` (`lib/startup/tasks/rust_sdk.dart:62-64`) passes `AuthenticatorType.local` to the Rust SDK whenever `env.authenticatorType.isFirebase`, so all workspace data (SQLite/RocksDB/Collab) stays offline-first locally while Rust's `firebase_sync.rs` polls `<appDataDir>/firebase_session.json` every 3 seconds.
- **Startup gate (`lib/user/presentation/screens/splash_screen.dart`):**
  - `SplashScreen` calls `SplashBloc` -> `AuthService.getUser()` -> `UserBackendService.getCurrentUserProfile()`.
  - If unauthenticated (`userProfile` missing in local Rust DB), `_handleUnauthenticated()` navigates to `SignInScreen` (`DesktopSignInScreen` or `MobileSignInScreen`), which includes an anonymous/guest fallback (`SignInAnonymousButtonV2`).
- **Firebase Auth (`lib/user/application/auth/firebase_auth_service.dart`):**
  - `signUpWithOAuth()` binds an in-process `HttpServer` on `http://localhost:<port>` and opens the external browser on **all platforms** (including Android).
  - Email/Password uses Firebase Identity Toolkit REST (`accounts:signInWithPassword`, `accounts:signUp`), though password reset / email verification / linking / deletion / re-auth / Account & Security UI are missing.
- **Post-login session contract:** Saving `<appDataDir>/firebase_session.json` (`uid`, `id_token`, `refresh_token`, `expires_at_ms`, `email`, `display_name`, `api_key`, `project_id`) plus updating/creating the local Rust `UserProfilePB` (`_ensureLocalWorkspaceUser`) keeps both Flutter and Rust sync aligned across platforms.

## 2. Views, Pages & Plugins Registration
- **Hierarchy:** `flowy-folder` (`ViewPB`: `Document=0`, `Grid=1`, `Board=2`, `Calendar=3`) persists tree structure in Collab/SQLite. Extended Notely layouts persist in `NotelyDatabaseViewPrefs` (`SharedPreferences` + view metadata) for `Gallery`, `List`, `Timeline`, `Feed`, `Dashboard`, and extended page kinds.
- **Tabs & Routing:** `TabsBloc` (`lib/workspace/application/tabs/tabs_bloc.dart`) renders pages via `makePlugin(pluginType, data)` (`lib/startup/plugin/plugin.dart`). Home/Workspace views are rendered by `DesktopHomeScreen` / `MobileHomeScreen`.
- **Custom Notely Sidebar Sections:** `SidebarFolder` & `SidebarSpace` render favorites, recent views, writing projects (`NotelyProjectsSidebarSection`), wikis, workspace pages, and trash with `SidebarCustomizationService`.

## 3. Database Engine
- **Rust core (`rust-lib/flowy-database2` + `collab-database`):** Supports `RichText`, `Number`, `DateTime`, `SingleSelect`, `MultiSelect`, `Checkbox`, `URL`, `Checklist`, `LastEditedTime`, `CreatedTime`, `Relation`, `Media`, `Summary`, `Translate`, `Status`, `Email`, `Phone`, `Rollup`, `Formula`.
- **Views (`lib/plugins/database/`):** `Grid` (Table), `Board`, `Calendar`, `Gallery`, `List`, `Timeline`, `Feed`, `Dashboard`.
  - `TimelinePage` (`lib/plugins/database/timeline/timeline_page.dart`) currently has basic Month/Week/Quarter/Day width scaling, simple scroll jump to Today, basic grouping, and row click, but lacks a collapsible synced side table, Hours/Year zoom, pinch/Ctrl+scroll zoom, drag-move/edge-resize date persistence, milestone diamonds, unscheduled "No date" dock, "+ New" row creation, dependency arrows, and Writing Project in-world story calendar support.

## 4. Editor & Existing Screenplay / Manuscript Features
- **Editor (`appflowy_editor`):** Custom block builders register in `lib/plugins/document/presentation/editor_configuration.dart` (`_buildBlockComponentBuilderMap`), slash items in `slash_menu_items_builder.dart`.
- **Screenplay & Novel blocks (`lib/plugins/document/presentation/editor_plugins/notely_studio/notely_writing_formats.dart`):**
  - Existing node types: `script_title`, `script_scene`, `script_action`, `script_character`, `script_parenthetical`, `script_dialogue`, `script_transition`, and `novel_title`, `novel_chapter`, `novel_body`, `novel_break`.
  - These node types are live user documents stored inside AppFlowy's `Document` collab blocks — **Part 2 Item 24 migration must preserve and migrate any existing standalone screenplay/manuscript documents cleanly before altering writing project storage**.
- **Existing Writing Projects (`lib/plugins/writing/`):**
  - `writing_project_models.dart`, `writing_project_store.dart`, `writing_project_block.dart`, `writing_project_sections.dart` already implement an early version of `WritingProject` in `SharedPreferences` (`notely_writing_projects_v1`), basic Novel/Screenplay tabs, Fountain codec, PDF/DOCX export, and daily word streak. Part 2 upgrades this in-place (preserving `notely_writing_projects_v1` + migrating existing docs via Item 24) to add multi-type Document Type Picker, nested project folders + restorable recycle bin, World docs (`Character`, `Location`, `World`) with `@`-mention linking + "Appears in", full paper-view Screenplay Editor with top 16-element toolbar + left tool rail + Analysis/Tools/History/Goals panels, 3-pane Novel Editor + Corkboard/Outline, advanced Net-New/Deadline/Session Goals + heatmap + local notifications, and full Notion-style Timeline view.

## 5. Theme & UI Chrome
- Unified via `NotelySemanticThemeBridge` (`packages/flowy_infra/lib/colorscheme/default_colorscheme.dart` + `appflowy_ui` `AppFlowyThemeData`) using neutral greys + single accent (`#1A6DC4`), compliant with WCAG AA (>= 4.5:1). All new Part 1 & Part 2 components must use theme tokens cleanly without colorful pills or hardcoded neon accents.
