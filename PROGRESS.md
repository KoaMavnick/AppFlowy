# Notely Development Progress Checklist (Android Auth + Writing Suite)

Legend: `[ ]` pending · `[~]` partial · `[s]` stubbed · `[!]` blocked · `[x]` done

Branch: `feat/android-auth-and-writing-suite`

## Phase 0 — Audit
- [x] **0.** Audit auth, views/pages/plugins, database engine, editor & screenplay/manuscript page types (`docs/ARCHITECTURE_NOTES.md`) — mapped auth flows, Rust `flowy-folder`/`flowy-database2`, `appflowy_editor` blocks, existing `script_*`/`novel_*` formats, and noted `/reference/*.png` files are absent on disk.

## Part 1 — Android Google Sign-In Fix
- [x] **1.** Diagnose Android Google Sign-In bug first (`docs/ANDROID_AUTH_DIAGNOSIS.md`, no fixes yet) — identified desktop `localhost` loopback reuse on Android (`firebase_auth_service.dart:144-228`), missing `google-services.json` & Gradle plugin, missing `firebase_auth`/`google_sign_in` plugins, 5-minute hang timeout, and `com.example.app_flowy` vs `io.notely.app` namespace mismatch.
- [x] **2.** Fix Android Google Sign-In natively (`google_sign_in` + `firebase_auth` on Android with `serverClientId`; keep Linux/desktop loopback gated behind desktop check; fix Gradle & package/config wiring) — `AndroidNativeGoogleAuth` + `MainActivity` channel reading `default_web_client_id`, conditional `google-services` Gradle plugin, `google-services.json.example`, and CI secret wiring.
- [x] **3.** Add ~15s timeouts and distinct UI error messages (cancelled by user, network error, developer config / ApiException 10 / 12500 / invalid SHA; never infinite spinner) — 15s timeouts across native & REST calls, `AuthFailureKind` classifier, `SignInStatusBanner` with cancel & distinct error copy.
- [x] **4.** Non-blocking offline-first startup ("Continue without account" + workspace usable offline without login gate) — `NotelyAuthStartupPolicy` + `SplashScreen` offline-first boot unless explicitly signed out, plus `"Continue without account"` button on Sign-In.
- [x] **5.** Email/password sign-in, sign-up, email verification & password reset on Android and Linux (REST on Linux without disturbing Linux Google flow) — `FirebaseAuthRestClient` + `FirebaseAuthExtrasRow` (Create Account + auto verification email, Forgot/Reset Password) preserving Linux Google loopback.
- [x] **6.** Account & Security settings page (linked methods Google + Email/Password, link/unlink guarding last method, change email, change password, delete account, re-authentication before sensitive actions) — `NotelyAccountSecuritySection` wired into Desktop `SettingsAccountView` & Mobile `UserSessionSettingGroup`.
- [x] **7.** Honest passwordless / OTP handling (Email-link sign-in if feasible, TOTP 2FA gated with honest "requires Identity Platform setup" note, SMS OTP out of scope) — wired Firebase Email-Link (`EMAIL_SIGNIN` + `oobCode`/link parser) and explicit Identity Platform setup notice for TOTP 2FA.
- [~] **8.** Verify Android debug APK build / CI readiness, confirm Linux Google sign-in unchanged, device test checklist (`docs/ANDROID_AUTH_FIX.md`) — verified `flutter analyze` & `android_firebase_auth_test.dart` and wrote `docs/ANDROID_AUTH_FIX.md`; local APK build not run because Android SDK/gradlew are absent on this host.

## Part 2 — Writing Projects, Screenplay/Novel Tools, Goals, Timeline
### W1. Project Structure
- [x] **9.** Writing Project container in sidebar (expandable folder-style entry grouped by type, per-project restorable Recycle Bin, project overview page with name/logline/synopsis/genre/status/cover/notes/project-wide word & page counts) — `NotelyProjectsSidebarSection` renders expandable project trees grouped by category with restorable Recycle Bin and `+ Add document`.
- [x] **10.** "+ Add document" two-pane Document Type Picker (left scrollable tile grid under categories, right details pane with description, Name, type-specific options, Cancel/Create) — `add_document_dialog.dart` desktop two-pane modal & mobile two-step full-screen picker.
- [x] **11.** Story / World of Story / Structure & Notes categories (Screenplay w/ "Split into episodes", Novel, Comic book, Audioplay, Stageplay; Character, Location, World; Outline, Beat sheet, Index cards board, Research notes, Timeline, Whiteboard, Generic note) — all 15 document types across 3 categories registered in `ProjectDocumentType`.
- [x] **12.** Scope honesty & preset labeling (Comic book, Audioplay, Stageplay cleanly implemented & labeled as screenplay-engine formatting presets with own element sets, page layouts, and export; no comic drawing tools) — explicitly labeled as preset formats in UI & `ProjectDocumentType`.
- [x] **13.** Reordering, nested folders inside projects, duplicate, rename, move between projects, and documented `.zip` project bundle export/import (documents + images + metadata) — `ProjectFolder`, sidebar actions (rename/dup/move/trash), and `WritingProjectZipCodec` tested end-to-end.

### W2. World Documents
- [x] **14.** Character doc (name, aliases, role, age, appearance, personality, backstory, goals, flaws, arc, linked relationships w/ label, image, custom key/value fields, rich Notely notes) — `CharacterDocEditor` with all fields, image picker, custom fields & character links.
- [x] **15.** Location doc (name, description, images, map/reference attachments, sub-locations, custom fields) — `LocationDocEditor` with gallery, map attachments, sub-locations & custom fields.
- [x] **16.** World doc (history, magic/tech, cultures, factions, rules starter sections inside Notely editor) — `WorldDocEditor` + `WorldProfileDetail.starter()`.
- [x] **17.** `@`-mention linking & backlinks across screenplay/novel/outline/notes (hover preview card, auto-generated "Appears in" list per Character/Location, rename updates links) — `ProjectMentionLinker`, `MentionPreviewStrip`, and atomic rename propagation verified in tests.

### W3. Screenplay Editor
- [x] **18.** Paper page view (monospace, standard screenplay margins & page size, real page breaks, page count, `(MORE)` / `(CONT'D)`, continuous view toggle) — `ScreenplayAnalyzer.paginate` + `ScreenplayStudioEditor` with Paper/Continuous segmented toggle.
- [x] **19.** Screenplay element toolbar (Scene, Action, Character, Parenthetical, Dialogue, Transition, Shot, Text, Note, Outline, New Act, End Act, Lyrics, Image, Sequence, Dual dialogue; collapsible, active highlight, Tab/Enter cycling, shortcuts, two-column Dual dialogue) — all 16 elements in collapsible bar, Tab/Enter cycling, shortcuts, and side-by-side Dual dialogue.
- [x] **20.** Character, Location, and Scene Heading (`INT.`/`EXT.` + known locations + times) autocomplete — live autocomplete chips pulled from `Character`/`Location` docs & script speakers.
- [x] **21.** Left tool rail (Project, Cards drag-to-reorder scenes, threaded/resolvable Comments on ranges, Analysis, Tools, History) — desktop vertical rail & mobile bottom sheet menu with working reorderable scene cards & resolvable comment threads.
- [x] **22.** Analysis panel (stats, runtime, offline spellcheck + AI grammar if configured else explicit note, formatting checker, word count, clickable Locations/Scenes, Dialogue/Non-dialogue/Character filters, progressive table-read reveal) — all free & implemented in `ScreenplayAnalyzer` + explicit BYOK AI grammar check notice.
- [x] **23.** Tools & History panels (find/replace w/ scope, lockable scene numbers, revision marks/colors, title page, headers/footers, PDF/Fountain/plain-text export + FDX feasibility note, Fountain/text import, auto & manual snapshots, visual diff, restore) — all tools wired including basic Final Draft v5 `.fdx` XML export and line-level snapshot diff/restore.
- [x] **24.** MIGRATION FIRST: Backup & migrate existing screenplay/manuscript docs into new Writing Project structure with zero data loss; test with sample data — `WritingProjectMigration` backs up v1 JSON (`SharedPreferences` + file), upgrades v1->v2 idempotently, and migrates standalone `script_*`/`novel_*` docs cleanly (`writing_v2_migration_and_world_test.dart` 4/4 passed).

### W4. Novel Editor
- [x] **25.** 3-pane Novel workspace (left chapter/scene tree w/ drag-reorder, split/merge, status, synopsis, POV & location world tags; center rich-text editor w/ distraction-free, typewriter scroll, font/spacing/width; right inspector) — `NovelStudioEditor` 3-pane layout with responsive mobile sheets.
- [x] **26.** Corkboard mode (reorderable synopsis cards) & Outline mode (table w/ status, POV, word count) — live mode switcher across Editor, Corkboard & Outline.
- [x] **27.** Compile/export (DOCX, PDF, Markdown w/ separators & title page; EPUB honesty check) + per-scene snapshots w/ diff & restore — `WritingExportService` + native `EpubBookCompiler` (valid EPUB 3 archive) + scene snapshots & visual diffs.

### W5. Goals, Stats & Streaks
- [x] **28.** Goals panel ("I will write [N] [pages | words | scenes | minutes] every [day | week | month]" + Set Goal, NET NEW writing rule defined & documented) — `WritingGoalsPanel` + `NetNewWritingCalculator` (deleting never subtracts credit).
- [x] **29.** Deadline goals (target + date, dynamic daily recalculation after missed days, skip days) & Session word-count timer mode — `requiredDailyForDeadline` recalculating around skip days + live stopwatch session goal bar.
- [x] **30.** Local writing history (per-day log, day/week/month bar charts, GitHub-style heatmap, current & longest streaks, totals, project aggregation) — `DailyWritingLog` history, Day/Week/Month bar chart, 20-week heatmap, streaks & aggregates.
- [x] **31.** Goal-reached local notifications on Desktop (`local_notifier`/`libnotify`) and Android (`NotificationManager` channel + Android 13+ permission) — `NotelyNotificationsScheduler.fireImmediateNotification` + Android `showImmediateNotification` channel.

### W6. Timeline View
- [ ] **32.** Notion-style Timeline layout (date axis w/ day numbers, today marker & vertical line, shaded weekends, non-overlapping lanes, `+ New` row, collapsible synced left table)
- [ ] **33.** Timeline toolbar (filter, sort, search, property visibility, primary `New` + templates dropdown)
- [ ] **34.** Timeline controls (Hours/Day/Week/Month/Quarter/Year zoom, Prev/Next/Today, range label, Ctrl+scroll/pinch zoom, pan, scrollbar, virtualized rows & time axis for thousands of rows)
- [ ] **35.** Timeline bars & interactions (drag move, edge resize updating dates, milestone diamonds for single date, "No date" list drag-to-schedule, row peek/modal/full page click)
- [ ] **36.** Date property / start+end pair picker, group by select/status into collapsible lanes, muted theme bar coloring
- [ ] **37.** Dependencies (arrows from relation property, optional push-dependants or honest partial status)
- [ ] **38.** Writing Project Story Timeline (events linked to scenes/characters/locations, custom in-world calendar / ordinal dates)
- [ ] **39.** Android Timeline gestures (horizontal pan, pinch zoom, tap to open, long-press-then-drag resize)

### W7. Finishing
- [ ] **40.** Visual consistency pass (existing Notely UI/sidebar structure, expandable project folders, neutral greys + single accent, no colored pills)
- [ ] **41.** Android responsiveness pass (project sidebar drawer, screenplay tool rail bottom sheet, horizontally scrollable element bar above keyboard, full-screen two-step Add Document flow)
- [ ] **42.** Final regression pass (Linux build + Android build/analyze + `cargo check`, confirm Linux Google sign-in intact, confirm migration intact, final `PROGRESS.md` & Known Limitations)
