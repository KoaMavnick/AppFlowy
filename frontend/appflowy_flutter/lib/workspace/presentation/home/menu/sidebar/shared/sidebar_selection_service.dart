import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';

/// Manages checkbox, Ctrl/Cmd-click, and Shift-click multi-selection across
/// the sidebar tree, including safe deduplication of nested parent/child
/// selections for bulk delete and bulk move.
class SidebarSelectionService {
  SidebarSelectionService._();

  static final SidebarSelectionService instance = SidebarSelectionService._();

  final ValueNotifier<Set<String>> selectedIdsNotifier =
      ValueNotifier<Set<String>>(<String>{});
  final ValueNotifier<bool> selectionModeNotifier = ValueNotifier<bool>(false);

  String? _anchorId;
  final Map<String, ViewPB> _viewsById = {};
  final Map<String, String> _parentById = {};
  final List<String> _visibleOrder = [];

  Set<String> get selectedIds => selectedIdsNotifier.value;
  bool get isSelectionMode => selectionModeNotifier.value;

  void beginFrameOrder() {
    _visibleOrder.clear();
  }

  void registerVisibleView(ViewPB view, String? parentId) {
    _viewsById[view.id] = view;
    if (parentId != null && parentId.isNotEmpty) {
      _parentById[view.id] = parentId;
    } else if (view.parentViewId.isNotEmpty) {
      _parentById[view.id] = view.parentViewId;
    }
    if (!_visibleOrder.contains(view.id)) {
      _visibleOrder.add(view.id);
    }
  }

  void enterSelectionMode([String? initialViewId]) {
    selectionModeNotifier.value = true;
    if (initialViewId != null && initialViewId.isNotEmpty) {
      final next = Set<String>.from(selectedIdsNotifier.value)..add(initialViewId);
      selectedIdsNotifier.value = next;
      _anchorId = initialViewId;
    }
  }

  void exitSelectionMode() {
    selectionModeNotifier.value = false;
    selectedIdsNotifier.value = <String>{};
    _anchorId = null;
  }

  void toggleSelectionMode() {
    if (selectionModeNotifier.value) {
      exitSelectionMode();
    } else {
      selectionModeNotifier.value = true;
    }
  }

  void toggleId(String viewId) {
    selectionModeNotifier.value = true;
    final next = Set<String>.from(selectedIdsNotifier.value);
    if (!next.add(viewId)) {
      next.remove(viewId);
    }
    selectedIdsNotifier.value = next;
    _anchorId = viewId;
  }

  void selectRange(
    String targetId, {
    List<String>? visibleOrderOverride,
  }) {
    selectionModeNotifier.value = true;
    final order = visibleOrderOverride ?? _visibleOrder;
    final anchor = _anchorId;
    if (anchor == null || !order.contains(anchor) || !order.contains(targetId)) {
      toggleId(targetId);
      return;
    }
    final a = order.indexOf(anchor);
    final b = order.indexOf(targetId);
    final start = a < b ? a : b;
    final end = a < b ? b : a;
    final next = Set<String>.from(selectedIdsNotifier.value)
      ..addAll(order.sublist(start, end + 1));
    selectedIdsNotifier.value = next;
  }

  void selectAllVisible() {
    selectionModeNotifier.value = true;
    selectedIdsNotifier.value = Set<String>.from(_visibleOrder);
  }

  /// Given arbitrary selected view IDs (which may include both parent folders
  /// and nested child pages), returns only top-level selected roots whose
  /// ancestors are NOT also selected. Prevents double-deletion / cycle errors.
  static List<String> deduplicateTopLevelRoots(
    Iterable<String> selectedIds,
    Map<String, String> parentById,
  ) {
    final selectedSet = selectedIds.toSet();
    final roots = <String>[];
    for (final id in selectedIds) {
      if (!selectedSet.contains(id)) continue;
      bool hasSelectedAncestor = false;
      String? cur = parentById[id];
      final seen = <String>{id};
      while (cur != null && cur.isNotEmpty && seen.add(cur)) {
        if (selectedSet.contains(cur)) {
          hasSelectedAncestor = true;
          break;
        }
        cur = parentById[cur];
      }
      if (!hasSelectedAncestor && !roots.contains(id)) {
        roots.add(id);
      }
    }
    return roots;
  }

  static bool isAncestorOf(
    String candidateAncestorId,
    String targetId,
    Map<String, String> parentById,
  ) {
    if (candidateAncestorId == targetId) return true;
    String? cur = parentById[targetId];
    final visited = <String>{targetId};
    while (cur != null && cur.isNotEmpty && visited.add(cur)) {
      if (cur == candidateAncestorId) return true;
      cur = parentById[cur];
    }
    return false;
  }

  Future<Map<String, String>> _buildAuthoritativeParentMap() async {
    final map = Map<String, String>.from(_parentById);
    final allViews = await ViewBackendService.getAllViews()
        .fold<List<ViewPB>>((r) => r.items, (_) => []);
    for (final v in allViews) {
      if (v.parentViewId.isNotEmpty) {
        map[v.id] = v.parentViewId;
      }
      for (final c in v.childViews) {
        map[c.id] = v.id;
      }
    }
    return map;
  }

  Set<String> _collectSubtreeIds(
    List<String> roots,
    Map<String, String> parentById,
  ) {
    final result = <String>{...roots};
    bool added = true;
    while (added) {
      added = false;
      for (final entry in parentById.entries) {
        if (result.contains(entry.value) && result.add(entry.key)) {
          added = true;
        }
      }
    }
    return result;
  }

  Future<int> bulkDeleteSelected(BuildContext context) async {
    final ids = selectedIdsNotifier.value;
    if (ids.isEmpty) return 0;

    final parentById = await _buildAuthoritativeParentMap();
    final roots = deduplicateTopLevelRoots(ids, parentById);
    if (roots.isEmpty) return 0;

    final allAffected = _collectSubtreeIds(roots, parentById);
    if (getIt.isRegistered<TabsBloc>()) {
      final tabsBloc = getIt<TabsBloc>();
      for (final id in allAffected) {
        tabsBloc.add(TabsEvent.closeTab(id));
      }
    }

    final res = await ViewBackendService.deleteViews(viewIds: roots);
    final ok = res.fold((_) => true, (_) => false);
    if (ok) {
      exitSelectionMode();
      showToastNotification(
        message: 'Moved ${roots.length} item${roots.length == 1 ? '' : 's'} to Trash',
      );
      return roots.length;
    }
    return 0;
  }

  Future<int> bulkMoveSelected(
    BuildContext context, {
    required ViewPB targetParent,
  }) async {
    final ids = selectedIdsNotifier.value;
    if (ids.isEmpty) return 0;

    final parentById = await _buildAuthoritativeParentMap();
    final roots = deduplicateTopLevelRoots(ids, parentById);
    final movable = <String>[];
    for (final id in roots) {
      if (id == targetParent.id ||
          isAncestorOf(id, targetParent.id, parentById)) {
        continue;
      }
      movable.add(id);
    }

    if (movable.isEmpty) {
      showToastNotification(message: 'Cannot move a page into itself or a child');
      return 0;
    }

    int moved = 0;
    for (final id in movable) {
      final res = await ViewBackendService.moveViewV2(
        viewId: id,
        newParentId: targetParent.id,
        prevViewId: null,
      );
      if (res.isSuccess) moved++;
    }

    exitSelectionMode();
    if (moved > 0) {
      showToastNotification(
        message: 'Moved $moved item${moved == 1 ? '' : 's'} to "${targetParent.name.isEmpty ? 'Untitled' : targetParent.name}"',
      );
    }
    return moved;
  }

  @visibleForTesting
  void resetForTest() {
    selectedIdsNotifier.value = <String>{};
    selectionModeNotifier.value = false;
    _anchorId = null;
    _viewsById.clear();
    _parentById.clear();
    _visibleOrder.clear();
  }
}
