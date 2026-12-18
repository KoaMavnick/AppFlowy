import 'dart:convert';
import 'dart:typed_data';

import 'package:appflowy/plugins/writing/world_docs_and_mentions.dart';
import 'package:appflowy/plugins/writing/writing_project_migration.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';

/// Builds a valid minimal EPUB 3 archive using existing `archive` ZIP support.
class EpubBookCompiler {
  const EpubBookCompiler._();

  static Uint8List compileEpubBytes(
    WritingProject project, {
    required List<ProjectDocument> chapters,
    bool includeTitlePage = true,
    String separator = '* * *',
  }) {
    final archive = Archive();
    final esc = const HtmlEscape();

    // 1. mimetype MUST be stored uncompressed (Store method = 0 in ZIP if supported)
    final mimeBytes = utf8.encode('application/epub+zip');
    final mimeEntry = ArchiveFile('mimetype', mimeBytes.length, mimeBytes)
      ..compress = false;
    archive.addFile(mimeEntry);

    // 2. META-INF/container.xml
    const containerXml = '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';
    final containerBytes = utf8.encode(containerXml);
    archive.addFile(
      ArchiveFile('META-INF/container.xml', containerBytes.length, containerBytes),
    );

    final manifestItems = <String>[];
    final spineItems = <String>[];

    if (includeTitlePage) {
      final titleHtml = '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>${esc.convert(project.title)}</title></head>
<body>
  <div style="text-align:center;margin-top:4em;">
    <h1>${esc.convert(project.title)}</h1>
    <p><em>by ${esc.convert(project.author)}</em></p>
    ${project.logline.isNotEmpty ? '<p>${esc.convert(project.logline)}</p>' : ''}
  </div>
</body>
</html>''';
      final b = utf8.encode(titleHtml);
      archive.addFile(ArchiveFile('OEBPS/title.xhtml', b.length, b));
      manifestItems.add(
        '<item id="title" href="title.xhtml" media-type="application/xhtml+xml"/>',
      );
      spineItems.add('<itemref idref="title"/>');
    }

    final navLinks = <String>[];
    for (int i = 0; i < chapters.length; i++) {
      final ch = chapters[i];
      final fileName = 'chapter_${i + 1}.xhtml';
      final bodyHtml = ch.contentText
          .split('\n\n')
          .map((p) => p.trim() == '* * *' ? '<p style="text-align:center;">${esc.convert(separator)}</p>' : '<p>${esc.convert(p)}</p>')
          .join('\n');
      final xhtml = '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>${esc.convert(ch.name)}</title></head>
<body>
  <h2>${esc.convert(ch.name)}</h2>
  $bodyHtml
</body>
</html>''';
      final b = utf8.encode(xhtml);
      archive.addFile(ArchiveFile('OEBPS/$fileName', b.length, b));
      final itemId = 'chap_${i + 1}';
      manifestItems.add(
        '<item id="$itemId" href="$fileName" media-type="application/xhtml+xml"/>',
      );
      spineItems.add('<itemref idref="$itemId"/>');
      navLinks.add('<li><a href="$fileName">${esc.convert(ch.name)}</a></li>');
    }

    final navHtml = '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Contents</title></head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>Contents</h1>
    <ol>${navLinks.join('\n')}</ol>
  </nav>
</body>
</html>''';
    final navBytes = utf8.encode(navHtml);
    archive.addFile(ArchiveFile('OEBPS/nav.xhtml', navBytes.length, navBytes));
    manifestItems.add(
      '<item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>',
    );

    final opf = '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">notely-${esc.convert(project.id)}</dc:identifier>
    <dc:title>${esc.convert(project.title)}</dc:title>
    <dc:creator>${esc.convert(project.author)}</dc:creator>
    <dc:language>en</dc:language>
  </metadata>
  <manifest>
    ${manifestItems.join('\n    ')}
  </manifest>
  <spine>
    ${spineItems.join('\n    ')}
  </spine>
</package>''';
    final opfBytes = utf8.encode(opf);
    archive.addFile(ArchiveFile('OEBPS/content.opf', opfBytes.length, opfBytes));

    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }
}

class ManuscriptOutlineEntry {
  const ManuscriptOutlineEntry({
    required this.title,
    required this.level,
    required this.startOffset,
    required this.endOffset,
    this.isSceneBreak = false,
  });

  final String title;
  final int level; // 1 = # Chapter, 2 = ## Scene, 3 = ### Heading
  final int startOffset;
  final int endOffset;
  final bool isSceneBreak;
}

/// Parses `# Chapters`, `## Scenes`, `### Subheadings`, and `* * *` scene breaks
/// from ONE continuous manuscript document, plus pure chapter slice reordering.
class ManuscriptHeadingParser {
  const ManuscriptHeadingParser._();

  static List<ManuscriptOutlineEntry> parseOutline(String text) {
    if (text.isEmpty) return const [];
    final entries = <ManuscriptOutlineEntry>[];
    final lines = text.split('\n');
    int offset = 0;
    for (int i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final trimmed = raw.trim();
      final lineEnd = offset + raw.length;
      if (trimmed.startsWith('### ')) {
        entries.add(
          ManuscriptOutlineEntry(
            title: trimmed.substring(4).trim(),
            level: 3,
            startOffset: offset,
            endOffset: lineEnd,
          ),
        );
      } else if (trimmed.startsWith('## ')) {
        entries.add(
          ManuscriptOutlineEntry(
            title: trimmed.substring(3).trim(),
            level: 2,
            startOffset: offset,
            endOffset: lineEnd,
          ),
        );
      } else if (trimmed.startsWith('# ')) {
        entries.add(
          ManuscriptOutlineEntry(
            title: trimmed.substring(2).trim(),
            level: 1,
            startOffset: offset,
            endOffset: lineEnd,
          ),
        );
      } else if (trimmed == '* * *' || trimmed == '***') {
        entries.add(
          ManuscriptOutlineEntry(
            title: 'Scene break',
            level: 2,
            startOffset: offset,
            endOffset: lineEnd,
            isSceneBreak: true,
          ),
        );
      }
      offset = lineEnd + 1;
    }
    return entries;
  }

  /// Extracts top-level `# Heading` chapters so dragging an entry in the outline
  /// reorders that section inside the single continuous manuscript without
  /// splitting into multiple documents.
  static String reorderTopLevelChapters(
    String text,
    int oldChapterIndex,
    int newChapterIndex,
  ) {
    final headings =
        parseOutline(text).where((e) => e.level == 1 && !e.isSceneBreak).toList();
    if (headings.length < 2) return text;
    if (oldChapterIndex < 0 || oldChapterIndex >= headings.length) return text;
    var target = newChapterIndex;
    if (target > oldChapterIndex) target--;
    if (target < 0 || target >= headings.length || target == oldChapterIndex) {
      return text;
    }

    final preamble = text.substring(0, headings.first.startOffset);
    final slices = <String>[];
    for (int i = 0; i < headings.length; i++) {
      final start = headings[i].startOffset;
      final end = i + 1 < headings.length ? headings[i + 1].startOffset : text.length;
      slices.add(text.substring(start, end).trimRight());
    }
    final moved = slices.removeAt(oldChapterIndex);
    slices.insert(target, moved);
    return '$preamble${slices.join('\n\n')}'.trimRight();
  }
}

enum _NovelViewMode { editor, corkboard, outline }

class NovelStudioEditor extends StatefulWidget {
  const NovelStudioEditor({
    super.key,
    required this.project,
    required this.selectedDocId,
    required this.onSaveProject,
    required this.onSelectDocument,
  });

  final WritingProject project;
  final String selectedDocId;
  final ValueChanged<WritingProject> onSaveProject;
  final ValueChanged<String> onSelectDocument;

  @override
  State<NovelStudioEditor> createState() => _NovelStudioEditorState();
}

class _NovelStudioEditorState extends State<NovelStudioEditor> {
  _NovelViewMode _mode = _NovelViewMode.editor;
  bool _showInspector = true;
  bool _distractionFree = false;
  bool _typewriterScroll = false;
  bool _hasMergeBackup = false;
  String _fontFamily = 'serif'; // 'serif' | 'sans' | 'monospace'
  double _fontSize = 16;
  double _lineHeight = 1.65;
  double _editorWidth = 700;

  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  final TextEditingController _synopsisCtrl = TextEditingController();
  final TextEditingController _targetCtrl = TextEditingController();
  final ScrollController _editorScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _syncControllers();
    _checkMergeBackup();
  }

  Future<void> _checkMergeBackup() async {
    final has = await WritingProjectMigration.hasMergeBackup(widget.project.id);
    if (mounted && has != _hasMergeBackup) {
      setState(() => _hasMergeBackup = has);
    }
  }

  @override
  void didUpdateWidget(covariant NovelStudioEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedDocId != widget.selectedDocId ||
        oldWidget.project.id != widget.project.id) {
      _syncControllers();
    }
  }

  List<ProjectDocument> get _novelDocs {
    final list = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.novel)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  ProjectDocument? get _activeDoc {
    final docs = _novelDocs;
    if (docs.isEmpty) return null;
    for (final d in docs) {
      if (d.id == widget.selectedDocId) return d;
    }
    return docs.first;
  }

  void _syncControllers() {
    final doc = _activeDoc;
    if (doc == null) return;
    _titleCtrl.text = doc.name;
    if (_bodyCtrl.text != doc.contentText) {
      _bodyCtrl.text = doc.contentText;
    }
    _synopsisCtrl.text = doc.synopsis;
    _targetCtrl.text = '${doc.wordTarget}';
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _synopsisCtrl.dispose();
    _targetCtrl.dispose();
    _editorScrollCtrl.dispose();
    super.dispose();
  }

  void _saveActiveDoc(ProjectDocument updatedDoc) {
    final docs = widget.project.documents
        .map((d) => d.id == updatedDoc.id ? updatedDoc : d)
        .toList();
    final updatedProject = widget.project.copyWith(documents: docs);
    widget.onSaveProject(updatedProject);
    WritingProjectStore.instance.recordDocumentWordProgress(
      project: updatedProject,
      docId: updatedDoc.id,
      newWordCount: updatedDoc.wordCount,
    );
  }

  void _addChapterScene() {
    final docs = _novelDocs;
    final newDoc = ProjectDocument(
      id: 'doc_${nanoid(8)}',
      type: ProjectDocumentType.novel,
      name: 'Chapter ${docs.length + 1}',
      order: widget.project.documents.length,
      status: 'idea',
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    widget.onSaveProject(
      widget.project.copyWith(documents: [...widget.project.documents, newDoc]),
    );
    widget.onSelectDocument(newDoc.id);
  }

  void _splitSceneAtCursor() {
    final doc = _activeDoc;
    if (doc == null) return;
    final offset = _bodyCtrl.selection.baseOffset;
    if (offset <= 0 || offset >= _bodyCtrl.text.length) {
      showMessageToast('Place the cursor inside text to split this scene.');
      return;
    }
    final firstHalf = _bodyCtrl.text.substring(0, offset).trimRight();
    final secondHalf = _bodyCtrl.text.substring(offset).trimLeft();

    final secondDoc = ProjectDocument(
      id: 'doc_${nanoid(8)}',
      type: ProjectDocumentType.novel,
      name: '${doc.name} (Part 2)',
      order: doc.order + 1,
      status: doc.status,
      pov: doc.pov,
      locationTag: doc.locationTag,
      contentText: secondHalf,
      updatedAtIso: DateTime.now().toIso8601String(),
    );

    final docs = List<ProjectDocument>.from(widget.project.documents);
    final idx = docs.indexWhere((d) => d.id == doc.id);
    docs[idx] = doc.copyWith(contentText: firstHalf);
    docs.insert(idx + 1, secondDoc);

    _bodyCtrl.text = firstHalf;
    widget.onSaveProject(widget.project.copyWith(documents: docs));
    showMessageToast('Split into "${secondDoc.name}".');
  }

  void _mergeWithNextScene() {
    final docs = _novelDocs;
    final active = _activeDoc;
    if (active == null || docs.length < 2) return;
    final idx = docs.indexWhere((d) => d.id == active.id);
    if (idx < 0 || idx + 1 >= docs.length) {
      showMessageToast('Select a scene with a following scene to merge.');
      return;
    }
    final nextDoc = docs[idx + 1];
    final mergedText =
        '${active.contentText.trimRight()}\n\n* * *\n\n${nextDoc.contentText.trimLeft()}';
    final updatedAll = widget.project.documents
        .where((d) => d.id != nextDoc.id)
        .map((d) => d.id == active.id ? d.copyWith(contentText: mergedText) : d)
        .toList();
    _bodyCtrl.text = mergedText;
    widget.onSaveProject(widget.project.copyWith(documents: updatedAll));
    showMessageToast('Merged "${nextDoc.name}" into "${active.name}".');
  }

  Future<void> _showCompileDialog() async {
    bool includeTitlePage = true;
    String separator = '* * *';
    String format = 'docx';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Compile Novel Manuscript'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: includeTitlePage,
                  onChanged: (v) =>
                      setDlg(() => includeTitlePage = v ?? true),
                  title: const Text('Include title page'),
                ),
                DropdownButtonFormField<String>(
                  value: separator,
                  decoration: const InputDecoration(
                    labelText: 'Scene separator',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: '* * *', child: Text('* * *')),
                    DropdownMenuItem(value: '###', child: Text('###')),
                    DropdownMenuItem(value: '---', child: Text('Horizontal Rule')),
                  ],
                  onChanged: (v) => setDlg(() => separator = v ?? '* * *'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: format,
                  decoration: const InputDecoration(
                    labelText: 'Export format',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'docx', child: Text('Word (.docx)')),
                    DropdownMenuItem(value: 'pdf', child: Text('Book PDF (.pdf)')),
                    DropdownMenuItem(value: 'md', child: Text('Markdown (.md)')),
                    DropdownMenuItem(value: 'epub', child: Text('EPUB 3 (.epub)')),
                  ],
                  onChanged: (v) => setDlg(() => format = v ?? 'docx'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await _executeCompile(
                  format: format,
                  includeTitlePage: includeTitlePage,
                  separator: separator,
                );
              },
              child: const Text('Compile & Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _executeCompile({
    required String format,
    required bool includeTitlePage,
    required String separator,
  }) async {
    final chapters = _novelDocs;
    final synthetic = widget.project.copyWith(
      scenes: [
        for (int i = 0; i < chapters.length; i++)
          WritingScene(
            id: chapters[i].id,
            chapterTitle: chapters[i].name,
            title: chapters[i].name,
            synopsis: chapters[i].synopsis,
            bodyText: chapters[i].contentText,
            order: i,
          ),
      ],
    );

    final base = widget.project.title.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_');
    if (format == 'md') {
      final md = WritingExportService.exportMarkdown(synthetic);
      final saved = await WritingProjectStore.instance.saveTextToFile(
        content: md,
        dialogTitle: 'Compile Markdown',
        fileName: '$base.md',
      );
      if (saved != null) showMessageToast('Compiled Markdown: $saved');
    } else if (format == 'pdf') {
      final bytes = await WritingExportService.exportPdfBytes(synthetic);
      final saved = await WritingProjectStore.instance.saveBytesToFile(
        bytes: bytes,
        dialogTitle: 'Compile Novel PDF',
        fileName: '$base.pdf',
      );
      if (saved != null) showMessageToast('Compiled PDF: $saved');
    } else if (format == 'docx') {
      final bytes = WritingExportService.exportDocxBytes(synthetic);
      final saved = await WritingProjectStore.instance.saveBytesToFile(
        bytes: bytes,
        dialogTitle: 'Compile DOCX',
        fileName: '$base.docx',
      );
      if (saved != null) showMessageToast('Compiled DOCX: $saved');
    } else if (format == 'epub') {
      final bytes = EpubBookCompiler.compileEpubBytes(
        widget.project,
        chapters: chapters,
        includeTitlePage: includeTitlePage,
        separator: separator,
      );
      final saved = await WritingProjectStore.instance.saveBytesToFile(
        bytes: bytes,
        dialogTitle: 'Compile EPUB 3',
        fileName: '$base.epub',
      );
      if (saved != null) showMessageToast('Compiled EPUB: $saved');
    }
  }

  void _insertHeadingAtEnd(String headingSnippet) {
    final doc = _activeDoc;
    if (doc == null) return;
    final prefix = _bodyCtrl.text.trimRight().isEmpty
        ? ''
        : '${_bodyCtrl.text.trimRight()}\n\n';
    final nextText = '$prefix$headingSnippet';
    _bodyCtrl.text = nextText;
    _bodyCtrl.selection = TextSelection.collapsed(offset: nextText.length);
    _saveActiveDoc(doc.copyWith(contentText: nextText));
  }

  void _jumpToOutlineEntry(ManuscriptOutlineEntry entry) {
    final safeOffset = entry.startOffset.clamp(0, _bodyCtrl.text.length);
    _bodyCtrl.selection = TextSelection.collapsed(offset: safeOffset);
    if (_editorScrollCtrl.hasClients && _bodyCtrl.text.isNotEmpty) {
      final frac = (safeOffset / _bodyCtrl.text.length).clamp(0.0, 1.0);
      _editorScrollCtrl.animateTo(
        _editorScrollCtrl.position.maxScrollExtent * frac,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _mergeSplitDocsIntoOne() async {
    final merged =
        await WritingProjectMigration.mergeNovelDocumentsIntoOne(widget.project);
    widget.onSaveProject(merged);
    final single = merged.activeDocuments
        .where((d) => d.type == ProjectDocumentType.novel)
        .firstOrNull;
    if (single != null) {
      widget.onSelectDocument(single.id);
      _bodyCtrl.text = single.contentText;
    }
    if (mounted) {
      setState(() => _hasMergeBackup = true);
      showMessageToast('Merged into one continuous manuscript (backup saved).');
    }
  }

  Future<void> _undoMergeBackup() async {
    final restored = await WritingProjectMigration.restoreMergedManuscriptBackup(
      widget.project,
    );
    if (restored == null) return;
    widget.onSaveProject(restored);
    final first = restored.activeDocuments
        .where((d) => d.type == ProjectDocumentType.novel)
        .firstOrNull;
    if (first != null) {
      widget.onSelectDocument(first.id);
      _bodyCtrl.text = first.contentText;
    }
    if (mounted) {
      showMessageToast('Restored split chapters from backup.');
    }
  }

  Widget _buildLeftBinder(BuildContext context) {
    final docs = _novelDocs;
    final theme = Theme.of(context);

    // Single continuous manuscript mode: outline generated dynamically from
    // `# Chapters`, `## Scenes`, and `* * *` breaks in the active document.
    if (docs.length <= 1) {
      final active = _activeDoc;
      final outline = ManuscriptHeadingParser.parseOutline(_bodyCtrl.text);
      final topLevelChapters =
          outline.where((e) => e.level == 1 && !e.isSceneBreak).toList();

      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 6, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Manuscript Outline',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                  ),
                ),
                IconButton(
                  tooltip: 'Add chapter heading (# Chapter)',
                  icon: const Icon(Icons.add, size: 17),
                  onPressed: () => _insertHeadingAtEnd(
                    '# Chapter ${topLevelChapters.length + 1}\n\n',
                  ),
                ),
                IconButton(
                  tooltip: 'Insert scene break (* * *)',
                  icon: const Icon(Icons.horizontal_rule, size: 16),
                  onPressed: () => _insertHeadingAtEnd('* * *\n\n'),
                ),
              ],
            ),
          ),
          if (_hasMergeBackup)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              child: OutlinedButton(
                onPressed: _undoMergeBackup,
                child: const Text(
                  'Undo manuscript merge',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: outline.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Write headings with # Chapter or ## Scene in the manuscript to navigate here.',
                      style: TextStyle(fontSize: 12, color: theme.hintColor),
                    ),
                  )
                : topLevelChapters.length >= 2 &&
                        outline.length == topLevelChapters.length
                    ? ReorderableListView.builder(
                        itemCount: topLevelChapters.length,
                        onReorder: (oldIndex, newIndex) {
                          if (active == null) return;
                          final nextText =
                              ManuscriptHeadingParser.reorderTopLevelChapters(
                            _bodyCtrl.text,
                            oldIndex,
                            newIndex,
                          );
                          if (nextText != _bodyCtrl.text) {
                            _bodyCtrl.text = nextText;
                            _saveActiveDoc(active.copyWith(contentText: nextText));
                          }
                        },
                        itemBuilder: (ctx, i) {
                          final entry = topLevelChapters[i];
                          return ListTile(
                            key: ValueKey('ch_${i}_${entry.startOffset}'),
                            dense: true,
                            title: Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            onTap: () => _jumpToOutlineEntry(entry),
                          );
                        },
                      )
                    : ListView.builder(
                        itemCount: outline.length,
                        itemBuilder: (ctx, i) {
                          final entry = outline[i];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.only(
                              left: entry.level == 1
                                  ? 12
                                  : entry.level == 2
                                      ? 22
                                      : 32,
                              right: 8,
                            ),
                            title: Text(
                              entry.isSceneBreak ? '· · · scene break' : entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: entry.level == 1 ? 12.5 : 12,
                                fontWeight: entry.level == 1
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: entry.isSceneBreak ? theme.hintColor : null,
                              ),
                            ),
                            onTap: () => _jumpToOutlineEntry(entry),
                          );
                        },
                      ),
          ),
        ],
      );
    }

    // Legacy split-chapter projects remain untouched with an optional, reversible
    // "Merge into one document" action.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Chapters (Split)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
              ),
              IconButton(
                tooltip: 'Add chapter / scene',
                icon: const Icon(Icons.add, size: 17),
                onPressed: _addChapterScene,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: OutlinedButton.icon(
            onPressed: _mergeSplitDocsIntoOne,
            icon: const Icon(Icons.merge_type, size: 15),
            label: const Text(
              'Merge into one document',
              style: TextStyle(fontSize: 11.5),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ReorderableListView.builder(
            itemCount: docs.length,
            onReorder: (oldIndex, newIndex) {
              if (newIndex > oldIndex) newIndex--;
              final list = List<ProjectDocument>.from(docs);
              final moved = list.removeAt(oldIndex);
              list.insert(newIndex, moved);
              final orderMap = {
                for (int i = 0; i < list.length; i++) list[i].id: i,
              };
              final nextAll = widget.project.documents
                  .map(
                    (d) => orderMap.containsKey(d.id)
                        ? d.copyWith(order: orderMap[d.id]!)
                        : d,
                  )
                  .toList();
              widget.onSaveProject(widget.project.copyWith(documents: nextAll));
            },
            itemBuilder: (ctx, i) {
              final d = docs[i];
              final isSelected = d.id == _activeDoc?.id;
              return ListTile(
                key: ValueKey('novel_tree_${d.id}'),
                dense: true,
                selected: isSelected,
                title: Text(
                  d.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                subtitle: Text(
                  '${d.status} · ${d.wordCount}w',
                  style: TextStyle(fontSize: 10.5, color: theme.hintColor),
                ),
                onTap: () => widget.onSelectDocument(d.id),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildInspector(BuildContext context) {
    final doc = _activeDoc;
    if (doc == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final chars = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.character)
        .toList();
    final locs = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.location)
        .toList();
    final target = doc.wordTarget > 0 ? doc.wordTarget : 1500;
    final pct = (doc.wordCount / target).clamp(0.0, 1.0);

    final sceneEntry = widget.project.scenes.firstWhere(
      (s) => s.id == doc.id,
      orElse: () => WritingScene(id: doc.id, chapterTitle: doc.name, title: doc.name),
    );

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'Scene Inspector',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: ['idea', 'drafting', 'revised', 'final'].contains(doc.status)
              ? doc.status
              : 'drafting',
          decoration: const InputDecoration(
            labelText: 'Scene status',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'idea', child: Text('Idea')),
            DropdownMenuItem(value: 'drafting', child: Text('Drafting')),
            DropdownMenuItem(value: 'revised', child: Text('Revised')),
            DropdownMenuItem(value: 'final', child: Text('Final')),
          ],
          onChanged: (v) {
            if (v != null) _saveActiveDoc(doc.copyWith(status: v));
          },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: chars.any((c) => c.name == doc.pov) ? doc.pov : '',
          decoration: const InputDecoration(
            labelText: 'POV Character',
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Unassigned')),
            for (final c in chars)
              DropdownMenuItem(value: c.name, child: Text(c.name)),
          ],
          onChanged: (v) => _saveActiveDoc(doc.copyWith(pov: v ?? '')),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: locs.any((l) => l.name == doc.locationTag)
              ? doc.locationTag
              : '',
          decoration: const InputDecoration(
            labelText: 'Location',
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Unassigned')),
            for (final l in locs)
              DropdownMenuItem(value: l.name, child: Text(l.name)),
          ],
          onChanged: (v) =>
              _saveActiveDoc(doc.copyWith(locationTag: v ?? '')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _synopsisCtrl,
          onChanged: (v) => _saveActiveDoc(doc.copyWith(synopsis: v)),
          decoration: const InputDecoration(
            labelText: 'Scene synopsis',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _targetCtrl,
          keyboardType: TextInputType.number,
          onSubmitted: (v) {
            final parsed = int.tryParse(v.trim()) ?? 1500;
            _saveActiveDoc(doc.copyWith(wordTarget: parsed));
          },
          decoration: const InputDecoration(
            labelText: 'Scene word target',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: pct,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 4),
        Text(
          '${doc.wordCount} / $target words (${(pct * 100).round()}%)',
          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
        ),
        const Divider(height: 22),
        Row(
          children: [
            const Text(
              'Scene Snapshots',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
            const Spacer(),
            TextButton(
              onPressed: () {
                final snap = SceneSnapshot(
                  id: 'snap_${nanoid(6)}',
                  sceneId: doc.id,
                  label: 'v${sceneEntry.snapshots.length + 1}',
                  createdAtIso: DateTime.now().toIso8601String(),
                  contentText: doc.contentText,
                  wordCount: doc.wordCount,
                );
                final scenes = List<WritingScene>.from(widget.project.scenes);
                final idx = scenes.indexWhere((s) => s.id == doc.id);
                if (idx >= 0) {
                  scenes[idx] = scenes[idx].copyWith(
                    snapshots: [snap, ...scenes[idx].snapshots],
                  );
                } else {
                  scenes.add(sceneEntry.copyWith(snapshots: [snap]));
                }
                widget.onSaveProject(widget.project.copyWith(scenes: scenes));
              },
              child: const Text('Save'),
            ),
          ],
        ),
        for (final snap in sceneEntry.snapshots)
          ListTile(
            dense: true,
            title: Text('${snap.label} (${snap.wordCount}w)'),
            subtitle: Text(snap.createdAtIso, maxLines: 1),
            trailing: TextButton(
              onPressed: () {
                _bodyCtrl.text = snap.contentText;
                _saveActiveDoc(doc.copyWith(contentText: snap.contentText));
                showMessageToast('Restored ${snap.label}');
              },
              child: const Text('Restore'),
            ),
            onTap: () {
              final diff = computeLineDiff(snap.contentText, doc.contentText);
              showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('Snapshot Diff: ${snap.label}'),
                  content: SizedBox(
                    width: 440,
                    height: 300,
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
      ],
    );
  }

  Widget _buildCenterArea(BuildContext context, bool isCompact) {
    final doc = _activeDoc;
    final theme = Theme.of(context);
    if (doc == null) {
      return Center(
        child: FilledButton.icon(
          onPressed: _addChapterScene,
          icon: const Icon(Icons.add),
          label: const Text('Create First Chapter'),
        ),
      );
    }

    if (_mode == _NovelViewMode.corkboard) {
      final docs = _novelDocs;
      return ReorderableListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: docs.length,
        onReorder: (oldIndex, newIndex) {
          if (newIndex > oldIndex) newIndex--;
          final list = List<ProjectDocument>.from(docs);
          final moved = list.removeAt(oldIndex);
          list.insert(newIndex, moved);
          final orderMap = {for (int i = 0; i < list.length; i++) list[i].id: i};
          final nextAll = widget.project.documents
              .map(
                (d) => orderMap.containsKey(d.id)
                    ? d.copyWith(order: orderMap[d.id]!)
                    : d,
              )
              .toList();
          widget.onSaveProject(widget.project.copyWith(documents: nextAll));
        },
        itemBuilder: (_, i) {
          final d = docs[i];
          return Card(
            key: ValueKey('cork_${d.id}'),
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: theme.dividerColor),
            ),
            child: ListTile(
              title: Text(
                d.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${d.status.toUpperCase()} · ${d.wordCount}w${d.synopsis.isNotEmpty ? "\n${d.synopsis}" : ""}',
              ),
              trailing: const Icon(Icons.drag_handle),
              onTap: () {
                widget.onSelectDocument(d.id);
                setState(() => _mode = _NovelViewMode.editor);
              },
            ),
          );
        },
      );
    }

    if (_mode == _NovelViewMode.outline) {
      final docs = _novelDocs;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Scene')),
            DataColumn(label: Text('Status')),
            DataColumn(label: Text('POV')),
            DataColumn(label: Text('Location')),
            DataColumn(label: Text('Words')),
          ],
          rows: [
            for (final d in docs)
              DataRow(
                cells: [
                  DataCell(
                    Text(d.name),
                    onTap: () {
                      widget.onSelectDocument(d.id);
                      setState(() => _mode = _NovelViewMode.editor);
                    },
                  ),
                  DataCell(Text(d.status)),
                  DataCell(Text(d.pov.isEmpty ? '—' : d.pov)),
                  DataCell(Text(d.locationTag.isEmpty ? '—' : d.locationTag)),
                  DataCell(Text('${d.wordCount} / ${d.wordTarget}')),
                ],
              ),
          ],
        ),
      );
    }

    final fontFamily = _fontFamily == 'monospace'
        ? 'monospace'
        : _fontFamily == 'serif'
            ? 'serif'
            : null;
    final worldDocs = ProjectMentionLinker.worldDocuments(widget.project);

    return SingleChildScrollView(
      controller: _editorScrollCtrl,
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 16 : 36,
        vertical: _distractionFree ? 48 : 22,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _editorWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                onChanged: (v) => _saveActiveDoc(doc.copyWith(name: v)),
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: _fontSize + 7,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  hintText: 'Chapter / Scene Title',
                  border: InputBorder.none,
                ),
              ),
              if (worldDocs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Text(
                          'Insert @mention: ',
                          style: TextStyle(fontSize: 11, color: theme.hintColor),
                        ),
                        for (final w in worldDocs.take(8))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text(
                                '@${w.name}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                final txt = _bodyCtrl.text;
                                final sel = _bodyCtrl.selection;
                                final pos = sel.isValid ? sel.start : txt.length;
                                final nextText = txt.replaceRange(
                                  pos,
                                  sel.isValid ? sel.end : pos,
                                  '@${w.name} ',
                                );
                                _bodyCtrl.text = nextText;
                                _saveActiveDoc(
                                  doc.copyWith(contentText: nextText),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              TextField(
                controller: _bodyCtrl,
                maxLines: null,
                minLines: 18,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: _fontSize,
                  height: _lineHeight,
                ),
                decoration: const InputDecoration(
                  hintText: 'Write your story here... (type @Name to link Characters or Locations)',
                  border: InputBorder.none,
                ),
                onChanged: (val) {
                  _saveActiveDoc(doc.copyWith(contentText: val));
                  if (_typewriterScroll && _editorScrollCtrl.hasClients) {
                    _editorScrollCtrl.animateTo(
                      _editorScrollCtrl.position.maxScrollExtent * 0.55,
                      duration: const Duration(milliseconds: 120),
                      curve: Curves.easeOut,
                    );
                  }
                },
              ),
              const SizedBox(height: 12),
              MentionPreviewStrip(
                project: widget.project,
                text: _bodyCtrl.text,
                onOpenDocument: widget.onSelectDocument,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.of(context).size.width < 720;
    final theme = Theme.of(context);

    return Column(
      children: [
        Container(
          color: theme.cardColor,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (isCompact)
                  IconButton(
                    tooltip: 'Chapters & Scenes',
                    icon: const Icon(Icons.menu_book_outlined, size: 18),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      builder: (_) => SizedBox(
                        height: MediaQuery.of(context).size.height * 0.7,
                        child: _buildLeftBinder(context),
                      ),
                    ),
                  ),
                SegmentedButton<_NovelViewMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: _NovelViewMode.editor, label: Text('Editor')),
                    ButtonSegment(value: _NovelViewMode.corkboard, label: Text('Corkboard')),
                    ButtonSegment(value: _NovelViewMode.outline, label: Text('Outline')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Split scene at cursor',
                  icon: const Icon(Icons.call_split, size: 17),
                  onPressed: _splitSceneAtCursor,
                ),
                IconButton(
                  tooltip: 'Merge with next scene',
                  icon: const Icon(Icons.call_merge, size: 17),
                  onPressed: _mergeWithNextScene,
                ),
                FilterChip(
                  label: const Text('Focus', style: TextStyle(fontSize: 11.5)),
                  selected: _distractionFree,
                  onSelected: (v) => setState(() => _distractionFree = v),
                ),
                const SizedBox(width: 4),
                FilterChip(
                  label: const Text('Typewriter', style: TextStyle(fontSize: 11.5)),
                  selected: _typewriterScroll,
                  onSelected: (v) => setState(() => _typewriterScroll = v),
                ),
                const SizedBox(width: 6),
                DropdownButton<String>(
                  value: _fontFamily,
                  isDense: true,
                  items: const [
                    DropdownMenuItem(value: 'serif', child: Text('Serif')),
                    DropdownMenuItem(value: 'sans', child: Text('Sans')),
                    DropdownMenuItem(value: 'monospace', child: Text('Mono')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _fontFamily = v);
                  },
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Decrease font size',
                  icon: const Icon(Icons.text_decrease, size: 16),
                  onPressed: () =>
                      setState(() => _fontSize = (_fontSize - 1).clamp(12, 24)),
                ),
                IconButton(
                  tooltip: 'Increase font size',
                  icon: const Icon(Icons.text_increase, size: 16),
                  onPressed: () =>
                      setState(() => _fontSize = (_fontSize + 1).clamp(12, 24)),
                ),
                IconButton(
                  tooltip: 'Cycle line spacing (${_lineHeight.toStringAsFixed(2)})',
                  icon: const Icon(Icons.format_line_spacing, size: 17),
                  onPressed: () => setState(() {
                    _lineHeight = _lineHeight >= 2.0 ? 1.35 : _lineHeight + 0.2;
                  }),
                ),
                IconButton(
                  tooltip: 'Cycle width (${_editorWidth.round()}px)',
                  icon: const Icon(Icons.width_normal, size: 17),
                  onPressed: () => setState(() {
                    _editorWidth = _editorWidth >= 880 ? 580 : _editorWidth + 100;
                  }),
                ),
                FilledButton.tonalIcon(
                  onPressed: _showCompileDialog,
                  icon: const Icon(Icons.import_export, size: 16),
                  label: const Text('Compile'),
                ),
                if (!isCompact)
                  IconButton(
                    tooltip: _showInspector ? 'Hide inspector' : 'Show inspector',
                    icon: const Icon(Icons.vertical_split_outlined, size: 17),
                    onPressed: () =>
                        setState(() => _showInspector = !_showInspector),
                  )
                else
                  IconButton(
                    tooltip: 'Inspector',
                    icon: const Icon(Icons.info_outline, size: 17),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      builder: (_) => SizedBox(
                        height: MediaQuery.of(context).size.height * 0.72,
                        child: _buildInspector(context),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              if (!isCompact && !_distractionFree) ...[
                SizedBox(width: 220, child: _buildLeftBinder(context)),
                const VerticalDivider(width: 1),
              ],
              Expanded(child: _buildCenterArea(context, isCompact)),
              if (!isCompact && !_distractionFree && _showInspector) ...[
                const VerticalDivider(width: 1),
                SizedBox(width: 265, child: _buildInspector(context)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
