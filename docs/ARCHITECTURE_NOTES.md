# Notely Architecture Notes — Phase 0 Audit

## 1. Column Layout Block (`simple_columns` / `simple_column`)
- **Files:** `lib/plugins/document/presentation/editor_plugins/columns/` (`simple_columns_block_component.dart`, `simple_column_block_component.dart`, `simple_column_block_width_resizer.dart`, `simple_column_node_extension.dart`), `lib/plugins/document/application/document_rules.dart`.
- **Structure:** `simple_columns` contains child `simple_column` nodes, each storing `ratio` (`double`) and child block nodes (`[paragraphNode()]` by default). Width resizing uses `SimpleColumnBlockWidthResizer` updating sibling `ratio` attributes.
- **Root Cause of Item 10 (Column Editing Bug):**
  1. `editor_configuration.dart` & `command_shortcuts.dart` have **no** column-scoped command overrides (unlike `simple_table`, which defines `backspaceInTableCell` and `selectAllInTableCellCommand`). Built-in `appflowy_editor` `backspaceCommand` / `deleteCommand` traverse tree order out of `simple_column[i]` into sibling `simple_column[i-1]`, merging or deleting blocks across columns.
  2. `DocumentRules._removeColumnIfItIsEmpty` (`document_rules.dart:54-132`) runs on every `DeleteOperation` inside a `simple_column` and deletes the entire column (or collapses the entire `simple_columns` container) whenever a column's last child is deleted, rather than preserving an empty paragraph inside the column.
  3. `selectAllCommand` selects the entire document instead of scoping `Ctrl/Cmd+A` to the active `simple_column`, and `indentCommand`/`outdentCommand` (`Tab`/`Shift+Tab`) do not guard against crossing or empty-block column side effects.

## 2. To-Do Items, Habit Tracker & Widgets
- **In-Page To-Do List:** Built-in `TodoListBlockComponent` from `appflowy_editor` (`TodoListBlockKeys.type = 'todo_list'`, attributes `checked`, `due_date`, etc.) styled via `editor_configuration.dart`.
- **Global Tasks & Habit Tracker:** `lib/plugins/productivity/productivity_store.dart` (`GlobalTaskItem`, `HabitItem`, `ProductivityStore` backed by `SharedPreferences` keys `notely_global_tasks_v1` & `notely_habits_v1`) + `lib/plugins/productivity/productivity_blocks.dart` (`GlobalTasksBlockWidget`, `HabitTrackerBlockWidget`, `GlobalTasksPanel`, `HabitTrackerPanel`, desktop `NotelyMiniWindowPage`, Android `NotelyWidgetProvider.kt` via `io.notely.app/widget` channel).
- **Current Gaps:** `GlobalTasksPanel` & `HabitTrackerPanel` open modal dialogs for edit and lack inline title editing, inline due/repeat/reminder popovers, hover/swipe delete with Undo snackbar, habit archive vs delete, multi-select bulk actions, list height/density options, and widget-side edit/delete sync.

## 3. Card & Page-Link Blocks
- **Existing Blocks:** Inline page mentions (`MentionBlock` / `MentionLinkPreview`), `sub_page` block, `link_preview` web bookmark (`WebBookmarkBlockKeys`), `database_link_block`, `whiteboard` embed, and `writing_project` block (`writing_project_block.dart`).
- **Missing Notion-Style Card:** No dedicated `/card` or `/card_group` block exists with unified linking to pages, databases/views, whiteboards, writing-project docs, web URLs, or files, icon/description/cover metadata, live title sync, missing-target indicator, drag-from-sidebar-to-card, or mention <-> card conversion.

## 4. Templates
- **Built-in & Bundle Engine:** `lib/workspace/application/templates/` (`WorkspaceTemplateBundle`, `TemplateBundle`, `TemplateEngineService` storing custom templates in `SharedPreferences` `notely_custom_templates_v1`, `BuiltInTemplateBundles`) + `lib/workspace/presentation/templates/template_gallery_dialog.dart` + `lib/plugins/database/application/row/row_template_service.dart` (database row templates).
- **Current Gaps:** No "Save as template" from a selected group of blocks or live page with "include data" toggle for embedded databases, no live page-style template-edit mode with banner, limited placeholder substitution (`{{date}}`, `{{time}}`, `{{title}}`), and no unified template manager / backup export integration.

## 5. Page Locking & Encryption (`SecurityVaultService`)
- **Files:** `lib/plugins/security/notely_crypto.dart` (AES-256-GCM + PBKDF2-HMAC-SHA256), `lib/plugins/security/security_vault_service.dart`, `lib/plugins/security/security_widgets.dart`.
- **Root Cause of Item 20 (Title Overwrite Bug):**
  `SecurityVaultService.encryptViewDocument()` (`security_vault_service.dart:240-246`) calls `ViewBackendService.createOrphanView(viewId: viewId, layoutType: ViewLayoutPB.Document, name: 'Locked Note', ...)` when replacing the live document with the encrypted stub. That **overwrites the view's name with `'Locked Note'`** in `flowy-folder`, and `unlockAndDecryptView()` never restores the original title/icon or keeps titles readable.
