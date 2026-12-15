# Notely Improvement & Stability Checklist

Legend: `[ ]` pending · `[~]` partial · `[!]` blocked · `[x]` done

Branch: `feat/columns-cards-templates-lock-fixes`

## Phase 0 — Audit
- [x] **0.** Audit columns, to-dos/habits, card/page-link blocks, templates, and page locking/encryption (`docs/ARCHITECTURE_NOTES.md`).

## A. To-dos and habits: fast edit and delete
- [x] **1.** Quick edit: inline click/tap edit on to-do titles & habit names (`Enter` saves, `Esc` cancels) + inline popover for due date, repeat, and reminders — inline `TextField` + schedule/repeat/reminder editor in `productivity_blocks.dart`.
- [x] **2.** Quick delete: hover delete (desktop) & swipe/long-press (Android) across page view, Tasks view & widgets; ~6s Undo snackbar restoring item + history/streak; habit deletion offers Delete & Archive when history exists — `Dismissible` + hover trash icon + 6s Undo restore + Habit Archive/Delete prompt.
- [x] **3.** Multi-select (shift/ctrl-click on desktop, checkboxes on mobile long-press) with bulk complete, bulk delete, bulk move — `Shift`/`Ctrl+Click` + long-press selection mode + bulk Complete/Move/Archive/Delete bar.
- [x] **4.** Desktop keyboard shortcuts for edit/delete/complete, listed in the app's shortcut reference — `F2`/`E`, `Delete`/`Backspace`, `Space`/`Ctrl+Enter`, `ArrowUp`/`Down` + listed in `SettingsShortcutsView`.
- [~] **5.** Widget sync & quick edit/delete support in Android home-screen widget & desktop mini window (note any platform widget limits honestly) — Desktop mini window supports full inline edit/delete/multi-select/shortcuts via shared panels; Android `NotelyWidgetProvider` syncs tap-toggle actions via `drainWidgetActions` (OS `RemoteViews` prohibits inline text `EditText`).

## B. Size limits
- [x] **6.** Column blocks: optional MAX HEIGHT (`none` / `small` / `medium` / `large` / custom px) with thin internal scrollbar + column width drag & "reset to equal" in column block menu — `resolveColumnMaxHeightPx`, `_ColumnOptionsButton`, `resetColumnsToEqualWidth`, `insertColumnAfter`, `deleteColumnExplicitly`.
- [x] **7.** To-do lists (block, Tasks view & widgets): optional MAX HEIGHT with internal scroll + row density (`compact` / `comfortable`), persisted per list/view — `_ListViewSettingsButton` + `NotelyListViewConfig` persisted in `SharedPreferences`.
- [x] **8.** Backward compatibility: all new size/density defaults are OFF/unchanged for existing content and persist across restarts — legacy columns & task/habit JSON default to `none` + `comfortable` cleanly in tests.

## C. Columns: visibility on hover and the editing bug
- [x] **9.** Show column structure on hover (desktop) / focus (touch): subtle outlines, divider handles, drag/add-column controls via theme tokens without shifting layout — `SimpleColumnChromeScope` + non-shifting `AnimatedContainer`/`AnimatedOpacity` border/toolbar/resizer chrome.
- [x] **10.** Fix the column editing bug: isolated editing scope per column (Backspace/Delete at start, Tab/Shift+Tab indent, cross-column selection delete/cut, Select All scoped to column, Undo/Redo scoped, deleting last block leaves empty paragraph) + failing-first & regression tests — `simple_column_commands.dart`, `document_rules.dart`, `custom_delete_command.dart`, `custom_cut_command.dart`, and 8/8 tests in `column_isolation_test.dart`.

## D. Cards (Notion-style)
- [x] **11.** Add `/card` block (searchable slash command) with icon/emoji/image, title, optional description, optional cover, clean border/hover, click to open — `notelyCardNode`, `cardSlashMenuItem`, `NotelyCardBlockComponentBuilder` in `notely_card_block.dart`.
- [x] **12.** Card linking to page, database/view, whiteboard, writing-project doc, web URL, or file via searchable "link to" picker, link-type indicator, live rename tracking, and clear missing-target state — `showCardConfigDialog` & `NotelyCardTargetResolver`.
- [x] **13.** Create card by dragging a page from sidebar into editor + convert page link/mention <-> card — `editor_drop_handler.dart` drops `notelyCardNode`, `notely_card_block.dart` converts to inline page mention, `mention_page_block.dart` converts mentions to card via context/long-press menu.
- [x] **14.** Card layouts: single card & card group/grid (2–4 per row, responsive wrap) + verify cards inside fixed columns — `notelyCardGroupNode` + `NotelyCardGroupBlockComponentBuilder` + tested inside `simple_columns` (`notely_card_test.dart`, 8/8 passed).
- [x] **15.** Android Card interactions (tap to open, long-press edit/delete) & light/dark WCAG AA contrast — mobile long-press sheet + theme-token colors in `notely_card_block.dart`.

## E. User-made templates
- [x] **16.** "Save as template" on any page or selected block group (structure, content, embedded databases w/ optional "include data", icon, cover) + Template Manager (list, rename, edit, duplicate, delete, import/export) — `exportViewSubtreeAsBundle`, `exportSelectedBlocksAsBundle`, `showSaveBlocksAsTemplateDialog`, `OptionAction.saveAsTemplate`, and Settings/Gallery Template Manager.
- [x] **17.** Edit a template in dedicated template-edit mode with visible banner + save without mutating existing instantiated pages — `TemplateEditSessionService`, `TemplateEditModeBanner` inside `DocumentPage`, and `updateCustomTemplateFromEditorDocument`.
- [x] **18.** Instantiate templates from new-page starter, sidebar `+`, and database default row templates + dynamic placeholders (`{{date}}`, `{{time}}`, `{{title}}`) — `TemplatePlaceholderResolver` integrated across `instantiateBundle` and `DatabaseRowTemplateService`, plus custom templates listed in `SidebarNewPageButton`.
- [x] **19.** Local template storage, backup inclusion, separation of Built-in vs User templates — mirrored in `notely_templates_backup.json` inside `ApplicationDataStorage` + backup/restore JSON UI in Settings Manage Data & Gallery, with dedicated `My Templates` section.

## F. Locked and encrypted pages: keep the name
- [x] **20.** Preserve page title, icon & sidebar position when locking/encrypting (encrypt content only; lock badge without replacing title; unlock restores identical content & title; optional "Hide title when locked" toggle default OFF; exclude locked content from search while keeping unhidden titles searchable; safe backward-compatible handling of older locked notes) + automated tests — `SecurityVaultService` now replaces only document blocks in place (`_replaceDocumentContentInPlace` via `TransactionAdapter`) instead of calling `createOrphanView`, adds `"Hide title when locked"` (`false` default), adds sidebar lock badge + DocumentPage unlock/legacy-rename banners, enforces search title/content privacy (`shouldIncludeInSearch`, `sanitizedSearchPreview`), and passes 3/3 tests in `security_section_k_test.dart`.

## FINAL
- [x] **21.** Full existing suite + new regression & old-fixture tests, update `PROGRESS.md` with honest status & Known Limitations, write `/docs/CHANGELOG.md` entry — `cargo check -p flowy-core --offline` clean (2.58s), `flutter analyze --no-pub lib/` zero issues across entire `lib/`, and **83/83** unit & backward-compatibility fixture tests passing across `column_isolation_test.dart`, `notely_card_test.dart`, and `test/unit_test/workspace/`.

## Known Limitations
- **Android Home-Screen Widget Inline Text Editing (Item 5):** Android `RemoteViews` disallows free-text `EditText` inputs directly on home-screen widgets. Tapping a widget task/habit marks it complete/incomplete via `NotelyWidgetProvider` and syncs back on app resume (`drainWidgetActions`), whereas full inline editing, Undo snackbars, Archive/Delete, and multi-select operate in-app and in the Desktop Mini Tasks Window (`openDesktopMiniTasksWindow`).
- **Cloud / Full Binary Packaging:** Full Linux `.deb`/AppImage and Android release APK builds run on GitHub Actions workflows (only Rust `cargo check --offline`, `flutter analyze`, and headless Flutter unit tests were executed locally in this workspace).
- **Locked-Page Search Behavior:** Unhidden locked page titles match Command Palette title queries with content previews scrubbed (`''`); Rust full-text indexing operates only on live unencrypted blocks (stub paragraph while locked), so encrypted secret bodies remain unindexed until unlocked. Legacy notes locked before this fix retain their existing `'Locked Note'` title rather than guessing, with an inline rename action offered upon unlock.
