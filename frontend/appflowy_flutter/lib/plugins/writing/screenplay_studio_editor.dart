import 'dart:io';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/writing/add_document_dialog.dart';
import 'package:appflowy/plugins/writing/screenplay_analysis_and_export.dart';
import 'package:appflowy/plugins/writing/world_docs_and_mentions.dart';
import 'package:appflowy/plugins/writing/writing_goals_panel.dart';
import 'package:appflowy/plugins/writing/writing_project_migration.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';

enum _ScreenplayRailTab {
  project('Project', Icons.folder_open_outlined),
  cards('Cards', Icons.view_agenda_outlined),
  comments('Comments', Icons.comment_outlined),
  analysis('Analysis', Icons.analytics_outlined),
  tools('Tools', Icons.build_outlined),
  history('History', Icons.history_edu_outlined),
  goals('Goals', Icons.flag_outlined);

  const _ScreenplayRailTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum _ScriptFilterMode {
  all,
  dialogueOnly,
  nonDialogueOnly,
  characterOnly,
}

class ScreenplayStudioEditor extends StatefulWidget {
  const ScreenplayStudioEditor({
    super.key,
    required this.project,
    required this.document,
    required this.onSaveProject,
    required this.onSelectDocument,
    required this.onAddDocument,
  });

  final WritingProject project;
  final ProjectDocument document;
  final ValueChanged<WritingProject> onSaveProject;
  final ValueChanged<String> onSelectDocument;
  final VoidCallback onAddDocument;

  @override
  State<ScreenplayStudioEditor> createState() => _ScreenplayStudioEditorState();
}

class _ScreenplayStudioEditorState extends State<ScreenplayStudioEditor> {
  bool _toolbarCollapsed = false;
  bool _paperPageView = true;
  _ScreenplayRailTab? _activeRailTab = _ScreenplayRailTab.analysis;
  String? _activeLineId;
  _ScriptFilterMode _filterMode = _ScriptFilterMode.all;
  String? _filterCharacter;
  bool _tableReadMode = false;
  int _tableReadLimit = 1;
  RevisionColor _activeRevisionColor = RevisionColor.white;
  bool _sceneNumberingOn = true;
  bool _findProjectWide = false;
  String _aiGrammarSummary = '';
  bool _checkingAiGrammar = false;

  final Map<String, TextEditingController> _lineCtrls = {};
  final Map<String, TextEditingController> _dualCharCtrls = {};
  final Map<String, TextEditingController> _dualBodyCtrls = {};
  final Map<String, FocusNode> _lineFocusNodes = {};

  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ensureInitialLines();
  }

  @override
  void didUpdateWidget(covariant ScreenplayStudioEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id) {
      _clearLineControllers();
      _ensureInitialLines();
    }
  }

  void _ensureInitialLines() {
    final lines = widget.document.screenplayLines;
    if (lines.isNotEmpty) {
      _activeLineId ??= lines.first.id;
    }
  }

  void _clearLineControllers() {
    for (final c in _lineCtrls.values) {
      c.dispose();
    }
    for (final c in _dualCharCtrls.values) {
      c.dispose();
    }
    for (final c in _dualBodyCtrls.values) {
      c.dispose();
    }
    for (final f in _lineFocusNodes.values) {
      f.dispose();
    }
    _lineCtrls.clear();
    _dualCharCtrls.clear();
    _dualBodyCtrls.clear();
    _lineFocusNodes.clear();
    _activeLineId = null;
  }

  @override
  void dispose() {
    _clearLineControllers();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    super.dispose();
  }

  TextEditingController _ctrlFor(ScreenplayBlockLine line) {
    return _lineCtrls.putIfAbsent(
      line.id,
      () => TextEditingController(text: line.text),
    );
  }

  TextEditingController _dualCharCtrlFor(ScreenplayBlockLine line) {
    return _dualCharCtrls.putIfAbsent(
      line.id,
      () => TextEditingController(text: line.secondCharacter),
    );
  }

  TextEditingController _dualBodyCtrlFor(ScreenplayBlockLine line) {
    return _dualBodyCtrls.putIfAbsent(
      line.id,
      () => TextEditingController(text: line.secondDialogue),
    );
  }

  FocusNode _focusFor(String lineId) {
    return _lineFocusNodes.putIfAbsent(lineId, () => FocusNode());
  }

  List<ScreenplayBlockLine> get _lines {
    if (widget.document.screenplayLines.isEmpty) {
      return const [
        ScreenplayBlockLine(
          id: 'default_ln_1',
          type: ScreenplayElementType.scene,
          text: 'INT. LOCATION - DAY',
          sceneNumber: '1',
        ),
      ];
    }
    return widget.document.screenplayLines;
  }

  ScreenplayBlockLine get _activeLine {
    return _lines.firstWhere(
      (l) => l.id == _activeLineId,
      orElse: () => _lines.first,
    );
  }

  void _updateLines(List<ScreenplayBlockLine> nextLines) {
    final renumbered = _sceneNumberingOn && !widget.document.lockSceneNumbers
        ? _applyAutoSceneNumbers(nextLines)
        : nextLines;
    final plain = renumbered.map((l) => l.text).join('\n');
    final nextDoc = widget.document.copyWith(
      screenplayLines: renumbered,
      contentText: plain,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _commitDocument(nextDoc);
  }

  List<ScreenplayBlockLine> _applyAutoSceneNumbers(
    List<ScreenplayBlockLine> lines,
  ) {
    int n = 1;
    return lines.map((l) {
      if (l.type == ScreenplayElementType.scene) {
        return l.copyWith(sceneNumber: '${n++}');
      }
      return l;
    }).toList();
  }

  void _commitDocument(ProjectDocument nextDoc) {
    final nextDocs = widget.project.documents
        .map((d) => d.id == nextDoc.id ? nextDoc : d)
        .toList();
    final updatedProject = widget.project.copyWith(documents: nextDocs);
    widget.onSaveProject(updatedProject);
    WritingProjectStore.instance.recordDocumentWordProgress(
      project: updatedProject,
      docId: nextDoc.id,
      newWordCount: nextDoc.wordCount,
    );
  }

  void _setActiveLineType(ScreenplayElementType type) {
    final idx = _lines.indexWhere((l) => l.id == _activeLine.id);
    if (idx < 0) return;
    final next = List<ScreenplayBlockLine>.from(_lines);
    next[idx] = next[idx].copyWith(type: type);
    _updateLines(next);
  }

  void _insertLineAfter(ScreenplayBlockLine target, ScreenplayElementType nextType) {
    final idx = _lines.indexWhere((l) => l.id == target.id);
    final newLine = ScreenplayBlockLine(
      id: 'ln_${nanoid(6)}',
      type: nextType,
      text: '',
      revisionColorId: _activeRevisionColor.id,
      isStarredRevision: _activeRevisionColor != RevisionColor.white,
    );
    final next = List<ScreenplayBlockLine>.from(_lines);
    next.insert(idx < 0 ? next.length : idx + 1, newLine);
    setState(() => _activeLineId = newLine.id);
    _updateLines(next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusFor(newLine.id).requestFocus();
    });
  }

  void _deleteLine(String lineId) {
    if (_lines.length <= 1) return;
    final idx = _lines.indexWhere((l) => l.id == lineId);
    if (idx < 0) return;
    final next = List<ScreenplayBlockLine>.from(_lines)..removeAt(idx);
    final nextFocusId = next[idx > 0 ? idx - 1 : 0].id;
    setState(() => _activeLineId = nextFocusId);
    _updateLines(next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusFor(nextFocusId).requestFocus();
    });
  }

  void _jumpToLine(String lineId, int index) {
    setState(() => _activeLineId = lineId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusFor(lineId).requestFocus();
    });
  }

  static IconData _iconForElement(ScreenplayElementType el) {
    return switch (el) {
      ScreenplayElementType.scene => Icons.movie_creation_outlined,
      ScreenplayElementType.action => Icons.directions_run_rounded,
      ScreenplayElementType.character => Icons.person_outline,
      ScreenplayElementType.parenthetical => Icons.data_array_rounded,
      ScreenplayElementType.dialogue => Icons.chat_bubble_outline,
      ScreenplayElementType.transition => Icons.east_rounded,
      ScreenplayElementType.shot => Icons.videocam_outlined,
      ScreenplayElementType.text => Icons.notes_rounded,
      ScreenplayElementType.note => Icons.sticky_note_2_outlined,
      ScreenplayElementType.outline => Icons.format_list_bulleted,
      ScreenplayElementType.newAct => Icons.play_arrow_outlined,
      ScreenplayElementType.endAct => Icons.stop_outlined,
      ScreenplayElementType.lyrics => Icons.music_note_outlined,
      ScreenplayElementType.image => Icons.image_outlined,
      ScreenplayElementType.sequence => Icons.layers_outlined,
      ScreenplayElementType.dualDialogue => Icons.view_column_outlined,
    };
  }

  List<String> _autocompleteSuggestions(ScreenplayBlockLine line) {
    final chars = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.character)
        .map((d) => d.name.trim().toUpperCase())
        .where((n) => n.isNotEmpty)
        .toSet();
    final locs = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.location)
        .map((d) => d.name.trim().toUpperCase())
        .where((n) => n.isNotEmpty)
        .toSet();

    if (line.type == ScreenplayElementType.character) {
      final scriptChars = _lines
          .where((l) => l.type == ScreenplayElementType.character)
          .map((l) => l.text.trim().toUpperCase())
          .where((t) => t.isNotEmpty);
      final all = {...chars, ...scriptChars}.toList()..sort();
      final q = line.text.trim().toUpperCase();
      return all.where((c) => q.isEmpty || c.contains(q)).take(6).toList();
    }
    if (line.type == ScreenplayElementType.scene) {
      final raw = line.text.trim().toUpperCase();
      if (raw.isEmpty || !raw.contains('.')) {
        return const ['INT. ', 'EXT. ', 'INT./EXT. ', 'I/E. '];
      }
      if (!raw.contains(' - ')) {
        return [
          for (final l in locs) '$raw $l - DAY',
          for (final l in locs) '$raw $l - NIGHT',
          '${raw.replaceFirst(RegExp(r'\s+$'), '')} - DAY',
          '${raw.replaceFirst(RegExp(r'\s+$'), '')} - NIGHT',
        ].take(6).toList();
      }
      return const ['DAY', 'NIGHT', 'DAWN', 'DUSK', 'CONTINUOUS', 'LATER']
          .map((t) => '${raw.split(' - ').first} - $t')
          .toList();
    }
    return const [];
  }

  bool _isLineVisibleByFilter(ScreenplayBlockLine line, int index) {
    if (_tableReadMode && index >= _tableReadLimit) return false;
    switch (_filterMode) {
      case _ScriptFilterMode.all:
        return true;
      case _ScriptFilterMode.dialogueOnly:
        return line.type == ScreenplayElementType.character ||
            line.type == ScreenplayElementType.parenthetical ||
            line.type == ScreenplayElementType.dialogue ||
            line.type == ScreenplayElementType.dualDialogue;
      case _ScriptFilterMode.nonDialogueOnly:
        return line.type != ScreenplayElementType.character &&
            line.type != ScreenplayElementType.parenthetical &&
            line.type != ScreenplayElementType.dialogue &&
            line.type != ScreenplayElementType.dualDialogue;
      case _ScriptFilterMode.characterOnly:
        final target = (_filterCharacter ?? '').trim().toUpperCase();
        if (target.isEmpty) return true;
        if (line.type == ScreenplayElementType.scene) return true;
        if (line.type == ScreenplayElementType.character) {
          return line.text.trim().toUpperCase().startsWith(target);
        }
        if (line.type == ScreenplayElementType.dialogue ||
            line.type == ScreenplayElementType.parenthetical) {
          for (int k = index - 1; k >= 0; k--) {
            if (_lines[k].type == ScreenplayElementType.character) {
              return _lines[k].text.trim().toUpperCase().startsWith(target);
            }
            if (_lines[k].type == ScreenplayElementType.scene ||
                _lines[k].type == ScreenplayElementType.action) {
              break;
            }
          }
        }
        return false;
    }
  }

  Widget _buildElementToolbar(BuildContext context, {bool mobileBottom = false}) {
    final theme = Theme.of(context);
    final activeType = _activeLine.type;

    return Container(
      color: theme.cardColor,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        children: [
          if (!mobileBottom)
            IconButton(
              tooltip: _toolbarCollapsed
                  ? 'Expand element toolbar'
                  : 'Collapse element toolbar',
              icon: Icon(
                _toolbarCollapsed
                    ? Icons.chevron_right_rounded
                    : Icons.chevron_left_rounded,
                size: 18,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  setState(() => _toolbarCollapsed = !_toolbarCollapsed),
            ),
          if (!_toolbarCollapsed || mobileBottom)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final el in ScreenplayElementType.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Tooltip(
                          message: '${el.label} (${el.shortcut})',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _setActiveLineType(el),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                color: activeType == el
                                    ? theme.colorScheme.primary
                                        .withValues(alpha: 0.14)
                                    : Colors.transparent,
                                border: Border.all(
                                  color: activeType == el
                                      ? theme.colorScheme.primary
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _iconForElement(el),
                                    size: 14,
                                    color: activeType == el
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    el.label,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: activeType == el
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: activeType == el
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else
            Text(
              'Elements collapsed (${activeType.label})',
              style: TextStyle(fontSize: 11.5, color: theme.hintColor),
            ),
          if (!mobileBottom) ...[
            const SizedBox(width: 6),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Paper')),
                ButtonSegment(value: false, label: Text('Continuous')),
              ],
              selected: {_paperPageView},
              onSelectionChanged: (s) =>
                  setState(() => _paperPageView = s.first),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScriptCanvas(BuildContext context, bool isCompact) {
    final theme = Theme.of(context);
    final pages = ScreenplayAnalyzer.paginate(_lines);
    final suggestions = _autocompleteSuggestions(_activeLine);

    return Column(
      children: [
        if (widget.document.type.isScreenplayPreset)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.45),
            child: Text(
              '${widget.document.type.label} Formatting Preset — ${widget.document.type.description}',
              style: TextStyle(
                fontSize: 11.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_tableReadMode)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            child: Row(
              children: [
                const Text(
                  'Progressive Table-Read Mode',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _tableReadLimit = 1),
                  child: const Text('Reset'),
                ),
                FilledButton.tonal(
                  onPressed: () => setState(
                    () => _tableReadLimit =
                        (_tableReadLimit + 1).clamp(1, _lines.length),
                  ),
                  child: const Text('Reveal Next Line'),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(() => _tableReadMode = false),
                ),
              ],
            ),
          ),
        if (suggestions.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            color: theme.cardColor,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Autocomplete: ',
                    style: TextStyle(fontSize: 11, color: theme.hintColor),
                  ),
                  for (final s in suggestions)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        label: Text(s, style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          final line = _activeLine;
                          final ctrl = _ctrlFor(line);
                          ctrl.text = s;
                          ctrl.selection = TextSelection.collapsed(
                            offset: s.length,
                          );
                          final idx =
                              _lines.indexWhere((x) => x.id == line.id);
                          if (idx >= 0) {
                            final next = List<ScreenplayBlockLine>.from(_lines);
                            next[idx] = next[idx].copyWith(text: s);
                            _updateLines(next);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Container(
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.28),
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 10 : 28,
                vertical: 18,
              ),
              children: [
                if (_paperPageView)
                  for (int pIdx = 0; pIdx < pages.length; pIdx++)
                    _buildPaperSheet(
                      context,
                      pageNumber: pIdx + 1,
                      totalPages: pages.length,
                      items: pages[pIdx],
                      isCompact: isCompact,
                    )
                else
                  _buildPaperSheet(
                    context,
                    pageNumber: 1,
                    totalPages: 1,
                    items: [
                      for (int i = 0; i < _lines.length; i++)
                        PaginatedScreenplayLine(
                          line: _lines[i],
                          originalIndex: i,
                        ),
                    ],
                    isCompact: isCompact,
                    continuous: true,
                  ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        _insertLineAfter(_lines.last, _activeLine.type.nextOnEnter()),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text('Add ${_activeLine.type.nextOnEnter().label} line'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPaperSheet(
    BuildContext context, {
    required int pageNumber,
    required int totalPages,
    required List<PaginatedScreenplayLine> items,
    required bool isCompact,
    bool continuous = false,
  }) {
    final theme = Theme.of(context);
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 740),
        margin: const EdgeInsets.only(bottom: 20),
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 14 : 56,
          vertical: isCompact ? 18 : 40,
        ),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.65)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (widget.document.headerText.isNotEmpty)
                  Text(
                    widget.document.headerText,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      color: theme.hintColor,
                    ),
                  ),
                const Spacer(),
                if (!continuous)
                  Text(
                    '$pageNumber.',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: theme.hintColor,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (final entry in items)
              _buildScriptLineRow(context, entry, isCompact),
            if (widget.document.footerText.isNotEmpty || !continuous) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    widget.document.footerText,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      color: theme.hintColor,
                    ),
                  ),
                  const Spacer(),
                  if (!continuous)
                    Text(
                      'Page $pageNumber of $totalPages',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        color: theme.hintColor,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScriptLineRow(
    BuildContext context,
    PaginatedScreenplayLine entry,
    bool isCompact,
  ) {
    final line = entry.line;
    final theme = Theme.of(context);
    final highlighted = _activeLine.id == line.id;
    final dimmed = !_isLineVisibleByFilter(line, entry.originalIndex);

    EdgeInsets indent;
    TextAlign align = TextAlign.left;
    FontWeight weight = FontWeight.w400;
    FontStyle fontStyle = FontStyle.normal;

    switch (line.type) {
      case ScreenplayElementType.scene:
      case ScreenplayElementType.newAct:
      case ScreenplayElementType.endAct:
      case ScreenplayElementType.sequence:
        indent = EdgeInsets.zero;
        weight = FontWeight.w700;
        break;
      case ScreenplayElementType.character:
        indent = EdgeInsets.only(left: isCompact ? 64 : 180, right: 24);
        weight = FontWeight.w700;
        break;
      case ScreenplayElementType.parenthetical:
        indent = EdgeInsets.only(
          left: isCompact ? 48 : 140,
          right: isCompact ? 32 : 120,
        );
        fontStyle = FontStyle.italic;
        break;
      case ScreenplayElementType.dialogue:
        indent = EdgeInsets.only(
          left: isCompact ? 32 : 96,
          right: isCompact ? 24 : 96,
        );
        break;
      case ScreenplayElementType.transition:
        indent = EdgeInsets.only(left: isCompact ? 64 : 220);
        align = TextAlign.right;
        weight = FontWeight.w700;
        break;
      default:
        indent = EdgeInsets.zero;
    }

    final ctrl = _ctrlFor(line);
    final focus = _focusFor(line.id);
    final revColor = RevisionColor.fromId(line.revisionColorId);
    final commentsOnLine = widget.document.comments
        .where((c) => c.lineId == line.id && !c.resolved)
        .length;

    Widget editorField;
    if (line.type == ScreenplayElementType.dualDialogue) {
      final dualCharCtrl = _dualCharCtrlFor(line);
      final dualBodyCtrl = _dualBodyCtrlFor(line);
      editorField = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'SIDE A',
                  style: TextStyle(fontSize: 9.5, color: theme.hintColor),
                ),
                TextField(
                  controller: ctrl,
                  focusNode: focus,
                  maxLines: null,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Speaker A & dialogue...',
                    isDense: true,
                    border: InputBorder.none,
                  ),
                  onTap: () => setState(() => _activeLineId = line.id),
                  onChanged: (val) => _updateSingleLine(
                    line.id,
                    line.copyWith(text: val),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'SIDE B',
                  style: TextStyle(fontSize: 9.5, color: theme.hintColor),
                ),
                TextField(
                  controller: dualCharCtrl,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'SPEAKER B',
                    isDense: true,
                    border: InputBorder.none,
                  ),
                  onChanged: (val) => _updateSingleLine(
                    line.id,
                    line.copyWith(secondCharacter: val),
                  ),
                ),
                TextField(
                  controller: dualBodyCtrl,
                  maxLines: null,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Dialogue B...',
                    isDense: true,
                    border: InputBorder.none,
                  ),
                  onChanged: (val) => _updateSingleLine(
                    line.id,
                    line.copyWith(secondDialogue: val),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    } else {
      editorField = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.tab): () {
            _setActiveLineType(line.type.nextOnTab());
          },
          const SingleActivator(LogicalKeyboardKey.enter): () {
            _insertLineAfter(line, line.type.nextOnEnter());
          },
          const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
              _setActiveLineType(ScreenplayElementType.scene),
          const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
              _setActiveLineType(ScreenplayElementType.action),
          const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
              _setActiveLineType(ScreenplayElementType.character),
          const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
              _setActiveLineType(ScreenplayElementType.parenthetical),
          const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
              _setActiveLineType(ScreenplayElementType.dialogue),
          const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
              _setActiveLineType(ScreenplayElementType.transition),
        },
        child: TextField(
          controller: ctrl,
          focusNode: focus,
          maxLines: null,
          textAlign: align,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 13.5,
            height: 1.35,
            fontWeight: weight,
            fontStyle: fontStyle,
          ),
          decoration: InputDecoration(
            hintText: line.type.placeholder,
            isDense: true,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
            suffixText: entry.showContdSuffix ? " (CONT'D)" : null,
          ),
          onTap: () => setState(() => _activeLineId = line.id),
          onChanged: (val) => _updateSingleLine(
            line.id,
            line.copyWith(
              text: val,
              revisionColorId: _activeRevisionColor.id,
              isStarredRevision:
                  line.isStarredRevision ||
                  _activeRevisionColor != RevisionColor.white,
            ),
          ),
        ),
      );
    }

    return Opacity(
      opacity: dimmed ? 0.22 : 1.0,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: indent,
        decoration: BoxDecoration(
          color: highlighted
              ? theme.colorScheme.primary.withValues(alpha: 0.04)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: line.isStarredRevision && revColor != RevisionColor.white
              ? Border(left: BorderSide(color: Color(revColor.argb), width: 3))
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (line.type == ScreenplayElementType.scene &&
                    _sceneNumberingOn &&
                    line.sceneNumber.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5, right: 8),
                    child: Text(
                      line.sceneNumber,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.hintColor,
                      ),
                    ),
                  ),
                Expanded(child: editorField),
                if (commentsOnLine > 0)
                  IconButton(
                    tooltip: '$commentsOnLine open comment(s)',
                    icon: Icon(
                      Icons.comment_outlined,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: () => setState(
                      () => _activeRailTab = _ScreenplayRailTab.comments,
                    ),
                  ),
                if (highlighted)
                  PopupMenuButton<String>(
                    iconSize: 15,
                    icon: Icon(Icons.more_horiz, size: 15, color: theme.hintColor),
                    onSelected: (act) {
                      if (act == 'comment') {
                        _addCommentOnLine(line);
                      } else if (act == 'delete') {
                        _deleteLine(line.id);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'comment',
                        child: Text('Add threaded comment'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete line'),
                      ),
                    ],
                  ),
              ],
            ),
            if (entry.showMoreAfter)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '(MORE)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: theme.hintColor,
                    ),
                  ),
                ),
              ),
            if (highlighted && line.text.contains('@'))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: MentionPreviewStrip(
                  project: widget.project,
                  text: line.text,
                  onOpenDocument: widget.onSelectDocument,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _updateSingleLine(String lineId, ScreenplayBlockLine updatedLine) {
    final idx = _lines.indexWhere((l) => l.id == lineId);
    if (idx < 0) return;
    final next = List<ScreenplayBlockLine>.from(_lines);
    next[idx] = updatedLine;
    _updateLines(next);
  }

  Future<void> _addCommentOnLine(ScreenplayBlockLine line) async {
    final ctrl = TextEditingController();
    final commentBody = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Threaded Comment'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(
            labelText:
                'Comment on "${line.text.length > 36 ? "${line.text.substring(0, 36)}..." : line.text}"',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Post'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (commentBody == null || commentBody.isEmpty) return;

    final thread = ScriptCommentThread(
      id: 'cmt_${nanoid(6)}',
      lineId: line.id,
      excerpt: line.text.trim(),
      author: widget.project.author,
      body: commentBody,
      createdAtIso: DateTime.now().toIso8601String(),
      endOffset: line.text.length,
    );
    _commitDocument(
      widget.document.copyWith(
        comments: [...widget.document.comments, thread],
      ),
    );
    setState(() => _activeRailTab = _ScreenplayRailTab.comments);
  }

  Widget _buildSidePanelContent(BuildContext context, _ScreenplayRailTab tab) {
    final theme = Theme.of(context);
    switch (tab) {
      case _ScreenplayRailTab.project:
        final docs = widget.project.activeDocuments;
        return Column(
          children: [
            ListTile(
              dense: true,
              title: Text(
                widget.project.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              trailing: IconButton(
                tooltip: 'Add document',
                icon: const Icon(Icons.add, size: 18),
                onPressed: widget.onAddDocument,
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: [
                  for (final d in docs)
                    ListTile(
                      dense: true,
                      selected: d.id == widget.document.id,
                      leading: Icon(iconForProjectDocumentType(d.type), size: 16),
                      title: Text(d.name, style: const TextStyle(fontSize: 12.5)),
                      onTap: () => widget.onSelectDocument(d.id),
                    ),
                ],
              ),
            ),
          ],
        );

      case _ScreenplayRailTab.cards:
        final scenes = ScreenplayAnalyzer.extractScenes(_lines);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Scene Cards (Drag to Reorder Script)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.all(10),
                itemCount: scenes.length,
                onReorder: (oldIndex, newIndex) {
                  final reordered = ScreenplayAnalyzer.reorderScenes(
                    lines: _lines,
                    oldSceneIndex: oldIndex,
                    newSceneIndex: newIndex,
                  );
                  _clearLineControllers();
                  _updateLines(reordered);
                },
                itemBuilder: (ctx, i) {
                  final s = scenes[i];
                  return Card(
                    key: ValueKey('card_${s.headingLineId}_$i'),
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: theme.dividerColor),
                    ),
                    child: ListTile(
                      dense: true,
                      title: Text(
                        '${s.sceneNumber}. ${s.heading}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        s.preview.isEmpty ? 'Empty scene' : s.preview,
                        maxLines: 2,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onTap: () =>
                          _jumpToLine(s.headingLineId, s.startLineIndex),
                    ),
                  );
                },
              ),
            ),
          ],
        );

      case _ScreenplayRailTab.comments:
        final comments = widget.document.comments;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Text(
                    'Comments (${comments.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _addCommentOnLine(_activeLine),
                    icon: const Icon(Icons.add_comment_outlined, size: 15),
                    label: const Text('Add'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: comments.isEmpty
                  ? Center(
                      child: Text(
                        'No comments yet. Select a line and click Add.',
                        style: TextStyle(fontSize: 12, color: theme.hintColor),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(10),
                      children: [
                        for (final c in comments)
                          Card(
                            elevation: 0,
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(color: theme.dividerColor),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          c.excerpt,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: theme.hintColor,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          final next = widget.document.comments
                                              .map(
                                                (x) => x.id == c.id
                                                    ? x.copyWith(
                                                        resolved: !c.resolved,
                                                      )
                                                    : x,
                                              )
                                              .toList();
                                          _commitDocument(
                                            widget.document.copyWith(
                                              comments: next,
                                            ),
                                          );
                                        },
                                        child: Text(
                                          c.resolved ? 'Reopen' : 'Resolve',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    c.body,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      decoration: c.resolved
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  for (final rep in c.replies)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        left: 10,
                                        top: 6,
                                      ),
                                      child: Text(
                                        '${rep.author}: ${rep.body}',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  TextButton(
                                    onPressed: () => _replyToComment(c),
                                    child: const Text(
                                      'Reply',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );

      case _ScreenplayRailTab.analysis:
        return _buildAnalysisPanel(context);

      case _ScreenplayRailTab.tools:
        return _buildToolsPanel(context);

      case _ScreenplayRailTab.history:
        return _buildHistoryPanel(context);

      case _ScreenplayRailTab.goals:
        return WritingGoalsPanel(
          project: widget.project,
          activeDocument: widget.document,
          onUpdateProject: widget.onSaveProject,
        );
    }
  }

  Future<void> _replyToComment(ScriptCommentThread parent) async {
    final ctrl = TextEditingController();
    final body = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reply to Comment'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Reply'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (body == null || body.isEmpty) return;
    final next = widget.document.comments.map((c) {
      if (c.id != parent.id) return c;
      return c.copyWith(
        replies: [
          ...c.replies,
          ScriptCommentReply(
            id: 'r_${nanoid(5)}',
            author: widget.project.author,
            body: body,
            createdAtIso: DateTime.now().toIso8601String(),
          ),
        ],
      );
    }).toList();
    _commitDocument(widget.document.copyWith(comments: next));
  }

  Widget _buildAnalysisPanel(BuildContext context) {
    final theme = Theme.of(context);
    final stats = ScreenplayAnalyzer.computeStats(_lines);
    final formattingIssues = ScreenplayAnalyzer.checkFormatting(_lines);
    final spellingIssues = ScreenplayAnalyzer.checkOfflineSpelling(_lines);
    final scenes = ScreenplayAnalyzer.extractScenes(_lines);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'Document Statistics',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Chip(label: Text('${stats.pages} pages')),
            Chip(label: Text('${stats.words} words')),
            Chip(label: Text('${stats.scenes} scenes')),
            Chip(label: Text('~${stats.estimatedMinutes} min')),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Dialogue ${(stats.dialogueRatio * 100).round()}% / Action ${((1 - stats.dialogueRatio) * 100).round()}%',
          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: stats.dialogueRatio,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const Divider(height: 20),
        const Text(
          'Script Filters & Table-Read',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('All'),
              selected: _filterMode == _ScriptFilterMode.all,
              onSelected: (_) =>
                  setState(() => _filterMode = _ScriptFilterMode.all),
            ),
            ChoiceChip(
              label: const Text('Dialogue'),
              selected: _filterMode == _ScriptFilterMode.dialogueOnly,
              onSelected: (_) =>
                  setState(() => _filterMode = _ScriptFilterMode.dialogueOnly),
            ),
            ChoiceChip(
              label: const Text('Non-dialogue'),
              selected: _filterMode == _ScriptFilterMode.nonDialogueOnly,
              onSelected: (_) => setState(
                () => _filterMode = _ScriptFilterMode.nonDialogueOnly,
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.play_lesson_outlined, size: 14),
              label: const Text('Present Progressively'),
              onPressed: () => setState(() {
                _tableReadMode = true;
                _tableReadLimit = 1;
              }),
            ),
          ],
        ),
        if (stats.characters.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _filterMode == _ScriptFilterMode.characterOnly
                ? _filterCharacter
                : '',
            decoration: const InputDecoration(
              labelText: 'Character scenes filter',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('All Characters')),
              for (final ch in stats.characters)
                DropdownMenuItem(value: ch, child: Text(ch)),
            ],
            onChanged: (val) => setState(() {
              if (val == null || val.isEmpty) {
                _filterMode = _ScriptFilterMode.all;
                _filterCharacter = null;
              } else {
                _filterMode = _ScriptFilterMode.characterOnly;
                _filterCharacter = val;
              }
            }),
          ),
        ],
        const Divider(height: 20),
        Row(
          children: [
            const Text(
              'Check Spelling & Grammar',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const Spacer(),
            TextButton(
              onPressed: _checkingAiGrammar ? null : _runAiGrammarIfConfigured,
              child: Text(_checkingAiGrammar ? 'Checking...' : 'Check AI Grammar'),
            ),
          ],
        ),
        Text(
          _aiGrammarSummary.isNotEmpty
              ? _aiGrammarSummary
              : 'Offline spellcheck active (${spellingIssues.length} note(s)). Grammar analysis uses user BYOK AI provider if configured in Settings -> AI.',
          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
        ),
        for (final issue in spellingIssues)
          ListTile(
            dense: true,
            leading: const Icon(Icons.spellcheck, size: 16),
            title: Text(issue.message, style: const TextStyle(fontSize: 12)),
            onTap: () => _jumpToLine(issue.lineId, issue.lineIndex),
          ),
        const Divider(height: 20),
        Text(
          'Formatting Check (${formattingIssues.length})',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        if (formattingIssues.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'No formatting issues detected.',
              style: TextStyle(fontSize: 12, color: theme.hintColor),
            ),
          )
        else
          for (final issue in formattingIssues)
            ListTile(
              dense: true,
              leading: const Icon(Icons.warning_amber_rounded, size: 16),
              title: Text(issue.message, style: const TextStyle(fontSize: 12)),
              onTap: () => _jumpToLine(issue.lineId, issue.lineIndex),
            ),
        const Divider(height: 20),
        Text(
          'Scenes & Locations (${scenes.length})',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        for (final sc in scenes)
          ListTile(
            dense: true,
            leading: Text(
              sc.sceneNumber,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            title: Text(sc.heading, style: const TextStyle(fontSize: 12)),
            onTap: () => _jumpToLine(sc.headingLineId, sc.startLineIndex),
          ),
      ],
    );
  }

  Future<void> _runAiGrammarIfConfigured() async {
    setState(() => _checkingAiGrammar = true);
    try {
      final key = await NotelyAIByokService.instance.loadApiKey();
      if (key == null || key.trim().isEmpty) {
        if (!mounted) return;
        setState(() {
          _checkingAiGrammar = false;
          _aiGrammarSummary =
              'Offline Spellcheck Only: No AI API key configured in Settings -> AI.';
        });
        return;
      }
      final sampleText = _lines.map((l) => l.text).join('\n');
      final reply = await NotelyAIByokService.instance.sendPrompt(
        systemPrompt: 'You are a concise screenplay copy editor.',
        userPrompt: 'Check grammar concisely and list up to 5 concrete fixes.',
        contextText: sampleText,
      );
      if (mounted) {
        setState(() {
          _checkingAiGrammar = false;
          _aiGrammarSummary = reply;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _checkingAiGrammar = false;
          _aiGrammarSummary = 'AI grammar check failed: $e';
        });
      }
    }
  }

  Widget _buildToolsPanel(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'Find & Replace',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _findCtrl,
          decoration: const InputDecoration(
            labelText: 'Find text',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _replaceCtrl,
          decoration: const InputDecoration(
            labelText: 'Replace with',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _findProjectWide,
          onChanged: (v) => setState(() => _findProjectWide = v ?? false),
          title: const Text(
            'Scope: entire project',
            style: TextStyle(fontSize: 12),
          ),
        ),
        FilledButton.tonal(
          onPressed: _runFindAndReplace,
          child: const Text('Replace All'),
        ),
        const Divider(height: 20),
        const Text(
          'Scene Numbers & Revisions',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _sceneNumberingOn,
          onChanged: (v) {
            setState(() => _sceneNumberingOn = v);
            _updateLines(_lines);
          },
          title: const Text('Scene numbering', style: TextStyle(fontSize: 12.5)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: widget.document.lockSceneNumbers,
          onChanged: (v) =>
              _commitDocument(widget.document.copyWith(lockSceneNumbers: v)),
          title:
              const Text('Lock scene numbers', style: TextStyle(fontSize: 12.5)),
        ),
        DropdownButtonFormField<RevisionColor>(
          value: _activeRevisionColor,
          decoration: const InputDecoration(
            labelText: 'Active Revision Mark Color',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final c in RevisionColor.values)
              DropdownMenuItem(value: c, child: Text(c.label)),
          ],
          onChanged: (c) {
            if (c != null) setState(() => _activeRevisionColor = c);
          },
        ),
        const Divider(height: 20),
        const Text(
          'Title Page & Headers/Footers',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: widget.document.titlePageAuthor,
          decoration: const InputDecoration(
            labelText: 'Title page author',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) =>
              _commitDocument(widget.document.copyWith(titlePageAuthor: v)),
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: widget.document.headerText,
          decoration: const InputDecoration(
            labelText: 'Page header',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) =>
              _commitDocument(widget.document.copyWith(headerText: v)),
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: widget.document.footerText,
          decoration: const InputDecoration(
            labelText: 'Page footer',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) =>
              _commitDocument(widget.document.copyWith(footerText: v)),
        ),
        const Divider(height: 20),
        const Text(
          'Import & Export',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            OutlinedButton(
              onPressed: _exportPdf,
              child: const Text('PDF (Industry)'),
            ),
            OutlinedButton(
              onPressed: () async {
                final text = ScreenplayAnalyzer.toFountainText(widget.document);
                final saved = await WritingProjectStore.instance.saveTextToFile(
                  content: text,
                  dialogTitle: 'Export Fountain',
                  fileName: '${widget.document.name}.fountain',
                );
                if (saved != null) showMessageToast('Exported $saved');
              },
              child: const Text('Fountain'),
            ),
            OutlinedButton(
              onPressed: () async {
                final text = widget.document.effectivePlainText();
                final saved = await WritingProjectStore.instance.saveTextToFile(
                  content: text,
                  dialogTitle: 'Export Plain Text',
                  fileName: '${widget.document.name}.txt',
                );
                if (saved != null) showMessageToast('Exported $saved');
              },
              child: const Text('Plain Text'),
            ),
            OutlinedButton(
              onPressed: () async {
                final xml =
                    ScreenplayAnalyzer.toBasicFinalDraftFdx(widget.document);
                final saved = await WritingProjectStore.instance.saveTextToFile(
                  content: xml,
                  dialogTitle: 'Export Final Draft (.fdx)',
                  fileName: '${widget.document.name}.fdx',
                );
                if (saved != null) showMessageToast('Exported $saved');
              },
              child: const Text('FDX (Basic)'),
            ),
            OutlinedButton(
              onPressed: _importFountainOrText,
              child: const Text('Import Fountain/Text'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'FDX note: exports standard Final Draft v5 XML paragraphs (Scene/Action/Character/Parenthetical/Dialogue/Transition).',
          style: TextStyle(fontSize: 10.5, color: theme.hintColor),
        ),
      ],
    );
  }

  Future<void> _exportPdf() async {
    final synthetic = widget.project.copyWith(
      scenes: [
        WritingScene(
          id: widget.document.id,
          chapterTitle: widget.document.name,
          title: widget.document.name,
          bodyText: widget.document.effectivePlainText(),
        ),
      ],
    );
    final bytes = await WritingExportService.exportPdfBytes(synthetic);
    final saved = await WritingProjectStore.instance.saveBytesToFile(
      bytes: bytes,
      dialogTitle: 'Export Screenplay PDF',
      fileName: '${widget.document.name}.pdf',
    );
    if (saved != null) showMessageToast('Exported PDF: $saved');
  }

  Future<void> _importFountainOrText() async {
    final picked = await getIt<FilePickerService>().pickFiles();
    final path = picked?.files.firstOrNull?.path;
    if (path == null) return;
    final raw = await File(path).readAsString();
    final parsed = WritingProjectMigration.parseRawTextToScreenplayLines(raw);
    _clearLineControllers();
    _updateLines(parsed);
    showMessageToast('Imported ${parsed.length} screenplay elements.');
  }

  void _runFindAndReplace() {
    final needle = _findCtrl.text;
    if (needle.isEmpty) return;
    final rep = _replaceCtrl.text;
    if (_findProjectWide) {
      final docs = widget.project.documents.map((doc) {
        final nextLines = doc.screenplayLines
            .map((l) => l.copyWith(text: l.text.replaceAll(needle, rep)))
            .toList();
        return doc.copyWith(
          contentText: doc.contentText.replaceAll(needle, rep),
          screenplayLines: nextLines,
        );
      }).toList();
      _clearLineControllers();
      widget.onSaveProject(widget.project.copyWith(documents: docs));
    } else {
      final next = _lines
          .map((l) => l.copyWith(text: l.text.replaceAll(needle, rep)))
          .toList();
      _clearLineControllers();
      _updateLines(next);
    }
    showMessageToast('Replaced occurrences of "$needle".');
  }

  Widget _buildHistoryPanel(BuildContext context) {
    final matchingScene = widget.project.scenes.firstWhere(
      (s) => s.id == widget.document.id,
      orElse: () => WritingScene(
        id: widget.document.id,
        chapterTitle: 'Script',
        title: widget.document.name,
      ),
    );
    final snapshots = matchingScene.snapshots;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Local Snapshots & Diff',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
              FilledButton.tonal(
                onPressed: () {
                  final snap = SceneSnapshot(
                    id: 'snap_${nanoid(6)}',
                    sceneId: widget.document.id,
                    label: 'Snapshot #${snapshots.length + 1}',
                    createdAtIso: DateTime.now().toIso8601String(),
                    contentText: widget.document.effectivePlainText(),
                    wordCount: widget.document.wordCount,
                    revisionColor: _activeRevisionColor,
                  );
                  final existingIdx = widget.project.scenes
                      .indexWhere((s) => s.id == widget.document.id);
                  final scenes = List<WritingScene>.from(widget.project.scenes);
                  if (existingIdx >= 0) {
                    scenes[existingIdx] = scenes[existingIdx].copyWith(
                      snapshots: [snap, ...scenes[existingIdx].snapshots],
                    );
                  } else {
                    scenes.add(matchingScene.copyWith(snapshots: [snap]));
                  }
                  widget.onSaveProject(widget.project.copyWith(scenes: scenes));
                  showMessageToast('Saved snapshot.');
                },
                child: const Text('Save Snapshot'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(10),
            children: [
              for (final snap in snapshots)
                Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    title: Text('${snap.label} (${snap.wordCount}w)'),
                    subtitle: Text(snap.createdAtIso),
                    trailing: TextButton(
                      onPressed: () {
                        final restored = WritingProjectMigration
                            .parseRawTextToScreenplayLines(snap.contentText);
                        _clearLineControllers();
                        _updateLines(restored);
                        showMessageToast('Restored ${snap.label}');
                      },
                      child: const Text('Restore'),
                    ),
                    onTap: () {
                      final diff = computeLineDiff(
                        snap.contentText,
                        widget.document.effectivePlainText(),
                      );
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('Diff: ${snap.label} vs Current'),
                          content: SizedBox(
                            width: 460,
                            height: 320,
                            child: SingleChildScrollView(
                              child: Text(
                                diff.map((d) => '${d.prefix} ${d.text}').join('\n'),
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.of(context).size.width < 640;
    final theme = Theme.of(context);

    if (isCompact) {
      return Column(
        children: [
          Expanded(child: _buildScriptCanvas(context, true)),
          const Divider(height: 1),
          _buildElementToolbar(context, mobileBottom: true),
          Container(
            color: theme.cardColor,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in _ScreenplayRailTab.values)
                    TextButton.icon(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => SizedBox(
                          height: MediaQuery.of(context).size.height * 0.72,
                          child: _buildSidePanelContent(context, tab),
                        ),
                      ),
                      icon: Icon(tab.icon, size: 15),
                      label: Text(tab.label, style: const TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        _buildElementToolbar(context),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              // Left Tool Rail (icon + label)
              Container(
                width: 72,
                color: theme.cardColor,
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    for (final tab in _ScreenplayRailTab.values)
                      InkWell(
                        onTap: () => setState(() {
                          _activeRailTab = _activeRailTab == tab ? null : tab;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 4,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                width: 2.5,
                                color: _activeRailTab == tab
                                    ? theme.colorScheme.primary
                                    : Colors.transparent,
                              ),
                            ),
                            color: _activeRailTab == tab
                                ? theme.colorScheme.primary
                                    .withValues(alpha: 0.08)
                                : Colors.transparent,
                          ),
                          child: Column(
                            children: [
                              Icon(
                                tab.icon,
                                size: 18,
                                color: _activeRailTab == tab
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                tab.label,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: _activeRailTab == tab
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _activeRailTab == tab
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              if (_activeRailTab != null) ...[
                SizedBox(
                  width: 280,
                  child: _buildSidePanelContent(context, _activeRailTab!),
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(child: _buildScriptCanvas(context, false)),
            ],
          ),
        ),
      ],
    );
  }
}
