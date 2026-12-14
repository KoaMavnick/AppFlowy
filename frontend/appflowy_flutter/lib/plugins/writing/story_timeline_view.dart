import 'dart:math';

import 'package:appflowy/plugins/database/timeline/timeline_math.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';

/// W6 Item 38: Story Timeline inside a Writing Project supporting both
/// real calendar dates and fictional/in-world calendars (`Year 312, Day 4` /
/// sequence numbers), collapsible left table, track grouping, dependency links,
/// and direct linking to Scenes, Characters, and Locations.
class StoryTimelineView extends StatefulWidget {
  const StoryTimelineView({
    super.key,
    required this.project,
    this.timelineDocument,
    required this.onSaveProject,
    required this.onOpenDocument,
  });

  final WritingProject project;
  final ProjectDocument? timelineDocument;
  final ValueChanged<WritingProject> onSaveProject;
  final ValueChanged<String> onOpenDocument;

  @override
  State<StoryTimelineView> createState() => _StoryTimelineViewState();
}

class _StoryTimelineViewState extends State<StoryTimelineView> {
  bool _showSideTable = true;
  bool _groupByTrack = true;
  bool _inWorldMode = true;
  final Set<String> _collapsedTracks = {};
  final ScrollController _horizCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _inWorldMode = widget.timelineDocument?.useInWorldCalendar ?? true;
  }

  @override
  void dispose() {
    _horizCtrl.dispose();
    super.dispose();
  }

  List<StoryTimelineItem> get _items {
    if (widget.timelineDocument != null) {
      return widget.timelineDocument!.storyTimelineItems;
    }
    return [
      for (int i = 0; i < widget.project.timeline.length; i++)
        StoryTimelineItem(
          id: widget.project.timeline[i].id,
          title: widget.project.timeline[i].title,
          inWorldDate: widget.project.timeline[i].timeLabel,
          sequenceOrder: i + 1,
          track: widget.project.timeline[i].track,
          summary: widget.project.timeline[i].summary,
          linkedSceneDocId: widget.project.timeline[i].linkedSceneId,
        ),
    ];
  }

  void _saveItems(List<StoryTimelineItem> next) {
    if (widget.timelineDocument != null) {
      final docs = widget.project.documents
          .map(
            (d) => d.id == widget.timelineDocument!.id
                ? d.copyWith(
                    storyTimelineItems: next,
                    useInWorldCalendar: _inWorldMode,
                    updatedAtIso: DateTime.now().toIso8601String(),
                  )
                : d,
          )
          .toList();
      widget.onSaveProject(widget.project.copyWith(documents: docs));
      return;
    }

    final legacy = [
      for (int i = 0; i < next.length; i++)
        WritingTimelineEvent(
          id: next[i].id,
          title: next[i].title,
          timeLabel: next[i].inWorldDate,
          track: next[i].track,
          summary: next[i].summary,
          linkedSceneId: next[i].linkedSceneDocId,
          order: i,
        ),
    ];
    widget.onSaveProject(widget.project.copyWith(timeline: legacy));
  }

  Future<void> _editOrAddEvent([StoryTimelineItem? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final inWorldCtrl = TextEditingController(
      text: existing?.inWorldDate ?? 'Year 1, Day ${_items.length + 1}',
    );
    final trackCtrl =
        TextEditingController(text: existing?.track ?? 'Main Plot');
    final orderCtrl = TextEditingController(
      text: '${existing?.sequenceOrder ?? (_items.length + 1)}',
    );
    final summaryCtrl = TextEditingController(text: existing?.summary ?? '');
    String linkedSceneId = existing?.linkedSceneDocId ?? '';
    String linkedLocationId = existing?.linkedLocationDocId ?? '';
    String dependsOnId = existing?.dependsOnItemId ?? '';
    final linkedChars = List<String>.from(
      existing?.linkedCharacterDocIds ?? const <String>[],
    );

    final storyDocs = widget.project.activeDocuments
        .where(
          (d) =>
              d.type == ProjectDocumentType.screenplay ||
              d.type == ProjectDocumentType.novel ||
              d.type.isScreenplayPreset,
        )
        .toList();
    final charDocs = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.character)
        .toList();
    final locDocs = widget.project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.location)
        .toList();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add Story Event' : 'Edit Story Event'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Event title',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: inWorldCtrl,
                          decoration: InputDecoration(
                            labelText: _inWorldMode
                                ? 'In-world date (e.g. Year 312, Day 4)'
                                : 'Real calendar label (e.g. 2026-12-14)',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 90,
                        child: TextField(
                          controller: orderCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Order #',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: trackCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Plot Track / Lane',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: summaryCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Summary',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (storyDocs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: storyDocs.any((d) => d.id == linkedSceneId)
                          ? linkedSceneId
                          : '',
                      decoration: const InputDecoration(
                        labelText: 'Linked Scene / Chapter',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('None')),
                        for (final d in storyDocs)
                          DropdownMenuItem(value: d.id, child: Text(d.name)),
                      ],
                      onChanged: (v) =>
                          setDlg(() => linkedSceneId = v ?? ''),
                    ),
                  ],
                  if (locDocs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: locDocs.any((d) => d.id == linkedLocationId)
                          ? linkedLocationId
                          : '',
                      decoration: const InputDecoration(
                        labelText: 'Linked Location',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('None')),
                        for (final l in locDocs)
                          DropdownMenuItem(value: l.id, child: Text(l.name)),
                      ],
                      onChanged: (v) =>
                          setDlg(() => linkedLocationId = v ?? ''),
                    ),
                  ],
                  if (_items.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: _items.any(
                        (i) => i.id == dependsOnId && i.id != existing?.id,
                      )
                          ? dependsOnId
                          : '',
                      decoration: const InputDecoration(
                        labelText: 'Blocked by event',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('None')),
                        for (final i in _items)
                          if (i.id != existing?.id)
                            DropdownMenuItem(value: i.id, child: Text(i.title)),
                      ],
                      onChanged: (v) => setDlg(() => dependsOnId = v ?? ''),
                    ),
                  ],
                  if (charDocs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final ch in charDocs)
                            FilterChip(
                              label: Text(
                                ch.name,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              selected: linkedChars.contains(ch.id),
                              onSelected: (sel) => setDlg(() {
                                if (sel) {
                                  linkedChars.add(ch.id);
                                } else {
                                  linkedChars.remove(ch.id);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final item = StoryTimelineItem(
        id: existing?.id ?? 'stl_${nanoid(6)}',
        title: titleCtrl.text.trim().isEmpty
            ? 'Untitled Event'
            : titleCtrl.text.trim(),
        inWorldDate: inWorldCtrl.text.trim(),
        sequenceOrder: max(1, int.tryParse(orderCtrl.text.trim()) ?? 1),
        track: trackCtrl.text.trim().isEmpty ? 'Main Plot' : trackCtrl.text.trim(),
        summary: summaryCtrl.text.trim(),
        linkedSceneDocId: linkedSceneId,
        linkedCharacterDocIds: linkedChars,
        linkedLocationDocId: linkedLocationId,
        dependsOnItemId: dependsOnId,
      );
      final next = List<StoryTimelineItem>.from(_items);
      final idx = next.indexWhere((x) => x.id == item.id);
      if (idx >= 0) {
        next[idx] = item;
      } else {
        next.add(item);
      }
      next.sort((a, b) => a.sequenceOrder.compareTo(b.sequenceOrder));
      _saveItems(next);
    }

    titleCtrl.dispose();
    inWorldCtrl.dispose();
    trackCtrl.dispose();
    orderCtrl.dispose();
    summaryCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = [..._items]
      ..sort((a, b) => a.sequenceOrder.compareTo(b.sequenceOrder));
    final maxSlot = items.fold<int>(
      12,
      (prev, i) => max(prev, i.sequenceOrder + 2),
    );
    const slotWidth = 110.0;
    final canvasWidth = maxSlot * slotWidth;

    final tracks = _groupByTrack
        ? <String>{for (final it in items) it.track}.toList()
        : const <String>['All Events'];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: _showSideTable ? 'Collapse table' : 'Expand table',
                icon: Icon(
                  _showSideTable
                      ? Icons.view_sidebar_outlined
                      : Icons.view_sidebar,
                  size: 17,
                ),
                onPressed: () =>
                    setState(() => _showSideTable = !_showSideTable),
              ),
              const Text(
                'Story Timeline',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              FilterChip(
                label: Text(
                  _inWorldMode ? 'In-World Calendar' : 'Real Dates',
                  style: const TextStyle(fontSize: 11.5),
                ),
                selected: _inWorldMode,
                onSelected: (v) {
                  setState(() => _inWorldMode = v);
                  _saveItems(items);
                },
              ),
              FilterChip(
                label: const Text('Group by Track', style: TextStyle(fontSize: 11.5)),
                selected: _groupByTrack,
                onSelected: (v) => setState(() => _groupByTrack = v),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _editOrAddEvent(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Event'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              if (_showSideTable) ...[
                SizedBox(
                  width: 210,
                  child: ListView(
                    children: [
                      for (final tr in tracks) ...[
                        if (_groupByTrack)
                          InkWell(
                            onTap: () => setState(() {
                              if (_collapsedTracks.contains(tr)) {
                                _collapsedTracks.remove(tr);
                              } else {
                                _collapsedTracks.add(tr);
                              }
                            }),
                            child: Container(
                              height: 30,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              alignment: Alignment.centerLeft,
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.4),
                              child: Text(
                                tr,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        if (!_collapsedTracks.contains(tr))
                          for (final it in items.where(
                            (x) => !_groupByTrack || x.track == tr,
                          ))
                            ListTile(
                              dense: true,
                              title: Text(
                                it.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              subtitle: Text(
                                '${it.inWorldDate} · #${it.sequenceOrder}',
                                style: const TextStyle(fontSize: 10.5),
                              ),
                              onTap: () => _editOrAddEvent(it),
                            ),
                      ],
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                child: Scrollbar(
                  controller: _horizCtrl,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _horizCtrl,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: canvasWidth,
                      child: ListView(
                        children: [
                          // Sequence / In-World axis header
                          Container(
                            height: 36,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: theme.dividerColor),
                              ),
                            ),
                            child: Row(
                              children: [
                                for (int s = 1; s <= maxSlot; s++)
                                  Container(
                                    width: slotWidth,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      border: Border(
                                        right: BorderSide(
                                          color: theme.dividerColor
                                              .withValues(alpha: 0.3),
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      _inWorldMode ? 'Beat #$s' : 'Slot $s',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: theme.hintColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          for (final tr in tracks) ...[
                            if (_groupByTrack)
                              Container(
                                height: 30,
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.2),
                              ),
                            if (!_collapsedTracks.contains(tr))
                              for (final it in items.where(
                                (x) => !_groupByTrack || x.track == tr,
                              ))
                                SizedBox(
                                  height: 52,
                                  child: Stack(
                                    children: [
                                      Positioned(
                                        left: max(0, it.sequenceOrder - 1) *
                                            slotWidth,
                                        top: 6,
                                        width: slotWidth * 1.4,
                                        height: 40,
                                        child: InkWell(
                                          onTap: () => _editOrAddEvent(it),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Color(
                                                TimelineMath.mutedColorForLabel(
                                                  it.track,
                                                ),
                                              ).withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: Color(
                                                  TimelineMath
                                                      .mutedColorForLabel(
                                                    it.track,
                                                  ),
                                                ).withValues(alpha: 0.5),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  it.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        it.inWorldDate,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          color:
                                                              theme.hintColor,
                                                        ),
                                                      ),
                                                    ),
                                                    if (it.linkedSceneDocId
                                                        .isNotEmpty)
                                                      GestureDetector(
                                                        onTap: () =>
                                                            widget
                                                                .onOpenDocument(
                                                          it.linkedSceneDocId,
                                                        ),
                                                        child: Icon(
                                                          Icons.link_rounded,
                                                          size: 13,
                                                          color: theme
                                                              .colorScheme
                                                              .primary,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => _editOrAddEvent(),
                                icon: const Icon(Icons.add, size: 15),
                                label: const Text('+ New Story Event'),
                              ),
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
      ],
    );
  }
}
