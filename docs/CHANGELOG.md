# Notely Changelog

## Unreleased — Comprehensive Offline-First Workspace Release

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
