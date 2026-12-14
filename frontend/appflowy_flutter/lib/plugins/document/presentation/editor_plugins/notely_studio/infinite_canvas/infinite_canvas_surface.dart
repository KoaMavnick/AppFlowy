import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/canvas_auto_layout.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_cards.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_painter.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';

enum _CanvasTool {
  select,
  marquee,
  pan,
  pen,
  highlighter,
  eraser,
}

/// Interactive Infinite Whiteboard widget featuring pan/zoom navigation,
/// viewport node culling, in-place editable/resizable cards with `/` commands,
/// geometric shapes, sticky notes, attached connectors (`curved`/`straight`/
/// `elbow`), freehand pen/highlighter drawing, multi-select, group/lock/z-order,
/// copy/paste/duplicate, snap/align guides, undo/redo, and interactive minimap.
class InfiniteCanvasSurface extends StatefulWidget {
  const InfiniteCanvasSurface({
    super.key,
    required this.initialData,
    required this.editorState,
    required this.currentViewId,
    required this.onChanged,
    this.isFullscreen = false,
    this.onOpenFullscreen,
  });

  final InfiniteCanvasData initialData;
  final EditorState editorState;
  final String currentViewId;
  final ValueChanged<InfiniteCanvasData> onChanged;
  final bool isFullscreen;
  final VoidCallback? onOpenFullscreen;

  @override
  State<InfiniteCanvasSurface> createState() => _InfiniteCanvasSurfaceState();
}

class _InfiniteCanvasSurfaceState extends State<InfiniteCanvasSurface> {
  late InfiniteCanvasData _data = widget.initialData;
  _CanvasTool _tool = _CanvasTool.select;

  final Set<String> _selectedNodeIds = {};

  String? _selectedEdgeId;
  String? _connectSourceId;
  Offset? _connectWorldEnd;
  CanvasStrokeItem? _activeStroke;
  String _penColorHex = '#1A6DC4';

  Offset? _marqueeStartWorld;
  Rect? _marqueeWorldRect;
  List<double> _vGuides = [];
  List<double> _hGuides = [];

  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  List<CanvasNodeItem> _clipboard = [];

  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    _pushHistoryBaseline();
  }

  @override
  void didUpdateWidget(covariant InfiniteCanvasSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialData != widget.initialData) {
      _data = widget.initialData;
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    super.dispose();
  }

  void _pushHistoryBaseline() {
    _undoStack
      ..clear()
      ..add(jsonEncode(_data.toJson()));
  }

  void _recordUndoStep() {
    final snap = jsonEncode(_data.toJson());
    if (_undoStack.isNotEmpty && _undoStack.last == snap) return;
    _undoStack.add(snap);
    if (_undoStack.length > 40) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.length <= 1) return;
    final current = _undoStack.removeLast();
    _redoStack.add(current);
    final prev = InfiniteCanvasData.fromJsonString(_undoStack.last);
    setState(() {
      _data = prev;
      _selectedNodeIds.clear();
      _selectedEdgeId = null;
    });
    widget.onChanged(_data);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final nextJson = _redoStack.removeLast();
    _undoStack.add(nextJson);
    setState(() {
      _data = InfiniteCanvasData.fromJsonString(nextJson);
      _selectedNodeIds.clear();
      _selectedEdgeId = null;
    });
    widget.onChanged(_data);
  }

  void _commitDebounced({bool immediate = false, bool recordUndo = true}) {
    if (recordUndo) _recordUndoStep();
    _saveDebounce?.cancel();
    if (immediate) {
      widget.onChanged(_data);
      return;
    }
    _saveDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) widget.onChanged(_data);
    });
  }

  Offset _screenToWorld(Offset localPos, Size viewportSize) {
    return Offset(
      (localPos.dx - viewportSize.width / 2 - _data.panX) / _data.zoom,
      (localPos.dy - viewportSize.height / 2 - _data.panY) / _data.zoom,
    );
  }

  Rect _worldViewport(Size size) {
    final topLeft = _screenToWorld(Offset.zero, size);
    final bottomRight = _screenToWorld(Offset(size.width, size.height), size);
    return Rect.fromPoints(topLeft, bottomRight);
  }

  void _zoomAt(double factor, Offset focalLocal, Size viewportSize) {
    final beforeWorld = _screenToWorld(focalLocal, viewportSize);
    final nextZoom = (_data.zoom * factor).clamp(0.15, 3.0);
    setState(() {
      _data.zoom = nextZoom;
      _data.panX =
          focalLocal.dx - viewportSize.width / 2 - beforeWorld.dx * nextZoom;
      _data.panY =
          focalLocal.dy - viewportSize.height / 2 - beforeWorld.dy * nextZoom;
    });
    _commitDebounced(recordUndo: false);
  }

  void _fitAll(Size viewportSize) {
    if (_data.nodes.isEmpty) {
      setState(() {
        _data.panX = 0;
        _data.panY = 0;
        _data.zoom = 1.0;
      });
      _commitDebounced(recordUndo: false);
      return;
    }
    double minX = double.infinity, minY = double.infinity;
    double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final n in _data.nodes) {
      minX = math.min(minX, n.x);
      minY = math.min(minY, n.y);
      maxX = math.max(maxX, n.x + n.width);
      maxY = math.max(maxY, n.y + n.height);
    }
    final contentW = math.max(100.0, maxX - minX);
    final contentH = math.max(100.0, maxY - minY);
    final scaleX = (viewportSize.width - 120) / contentW;
    final scaleY = (viewportSize.height - 140) / contentH;
    final nextZoom = math.min(scaleX, scaleY).clamp(0.2, 1.4);
    final cx = (minX + maxX) / 2;
    final cy = (minY + maxY) / 2;
    setState(() {
      _data.zoom = nextZoom;
      _data.panX = -cx * nextZoom;
      _data.panY = -cy * nextZoom;
    });
    _commitDebounced(recordUndo: false);
  }

  int _nextZIndex() {
    var maxZ = 0;
    for (final n in _data.nodes) {
      if (n.zIndex > maxZ) maxZ = n.zIndex;
    }
    return maxZ + 1;
  }

  void _addNode(
    CanvasCardKind kind, {
    CanvasShapeType shapeType = CanvasShapeType.roundedRect,
    Offset? worldCenter,
  }) {
    final center = worldCenter ??
        Offset(
          -_data.panX / _data.zoom,
          -_data.panY / _data.zoom,
        );
    final jitter = (_data.nodes.length % 5) * 18.0;
    final item = CanvasNodeItem(
      id: nanoid(8),
      kind: kind,
      shapeType: shapeType,
      title: switch (kind) {
        CanvasCardKind.note => 'New Card',
        CanvasCardKind.sticky => 'Sticky Note',
        CanvasCardKind.shape => shapeType == CanvasShapeType.line ||
                shapeType == CanvasShapeType.arrow
            ? ''
            : shapeType.label,
        CanvasCardKind.pageLink => 'Linked Page',
        CanvasCardKind.databaseView => 'Database View',
        CanvasCardKind.image => 'Image',
        CanvasCardKind.audio => 'Audio Clip',
        CanvasCardKind.video => 'Video Embed',
        CanvasCardKind.bookmark => 'Web Bookmark',
        CanvasCardKind.code => 'Code / HTML',
        CanvasCardKind.equation => 'Equation',
      },
      body: kind == CanvasCardKind.code ? '// code or HTML snippet' : '',
      x: center.dx - 110 + jitter,
      y: center.dy - 60 + jitter,
      width: kind == CanvasCardKind.shape ? 164 : 236,
      height: kind == CanvasCardKind.shape
          ? 110
          : (kind == CanvasCardKind.image ||
                  kind == CanvasCardKind.databaseView ||
                  kind == CanvasCardKind.video)
              ? 156
              : 128,
      colorHex: kind == CanvasCardKind.sticky ? '#C28E0E' : '#1A6DC4',
      zIndex: _nextZIndex(),
    );
    setState(() {
      _data.nodes.add(item);
      _selectedNodeIds
        ..clear()
        ..add(item.id);
      _selectedEdgeId = null;
      _tool = _CanvasTool.select;
    });
    _commitDebounced(immediate: true);
    if (kind == CanvasCardKind.pageLink ||
        kind == CanvasCardKind.databaseView ||
        kind == CanvasCardKind.image ||
        kind == CanvasCardKind.audio ||
        kind == CanvasCardKind.video ||
        kind == CanvasCardKind.bookmark ||
        kind == CanvasCardKind.equation) {
      _editNode(item);
    }
  }

  void _addChildFrom(CanvasNodeItem source, Offset dir) {
    const gapX = 290.0;
    const gapY = 175.0;
    final newNode = CanvasNodeItem(
      id: nanoid(8),
      title: 'Branch Idea',
      body: 'Edit in place or type / for shortcuts',
      x: source.x + dir.dx * gapX,
      y: source.y + dir.dy * gapY,
      colorHex: source.colorHex,
      zIndex: _nextZIndex(),
    );
    final edge = CanvasEdgeItem(
      id: nanoid(8),
      fromId: source.id,
      toId: newNode.id,
    );
    setState(() {
      _data.nodes.add(newNode);
      _data.edges.add(edge);
      _selectedNodeIds
        ..clear()
        ..add(newNode.id);
      _selectedEdgeId = null;
      if (_data.layoutMode != CanvasLayoutMode.freeform) {
        CanvasAutoLayout.applyLayout(
          mode: _data.layoutMode,
          nodes: _data.nodes,
          edges: _data.edges,
        );
      }
    });
    _commitDebounced(immediate: true);
  }

  void _handleNodeTap(CanvasNodeItem node) {
    if (_connectSourceId != null && _connectSourceId != node.id) {
      final exists = _data.edges.any(
        (e) =>
            (e.fromId == _connectSourceId && e.toId == node.id) ||
            (e.fromId == node.id && e.toId == _connectSourceId),
      );
      if (!exists) {
        setState(() {
          _data.edges.add(
            CanvasEdgeItem(
              id: nanoid(8),
              fromId: _connectSourceId!,
              toId: node.id,
            ),
          );
        });
        _commitDebounced(immediate: true);
      }
      setState(() {
        _connectSourceId = null;
        _connectWorldEnd = null;
        _selectedNodeIds
          ..clear()
          ..add(node.id);
      });
      return;
    }

    final isShift = HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (isShift) {
        if (_selectedNodeIds.contains(node.id)) {
          _selectedNodeIds.remove(node.id);
        } else {
          _selectedNodeIds.add(node.id);
        }
      } else {
        if (node.groupId.isNotEmpty) {
          _selectedNodeIds
            ..clear()
            ..addAll(
              _data.nodes
                  .where((n) => n.groupId == node.groupId)
                  .map((n) => n.id),
            );
        } else {
          _selectedNodeIds
            ..clear()
            ..add(node.id);
        }
      }
      _selectedEdgeId = null;
    });
  }

  void _deleteSelected() {
    if (_selectedNodeIds.isEmpty) {
      if (_selectedEdgeId != null) {
        setState(() {
          _data.edges.removeWhere((e) => e.id == _selectedEdgeId);
          _selectedEdgeId = null;
        });
        _commitDebounced(immediate: true);
      }
      return;
    }
    final doomed = _selectedNodeIds.toSet();
    setState(() {
      _data.nodes.removeWhere((n) => doomed.contains(n.id) && !n.locked);
      final remainingIds = {for (final n in _data.nodes) n.id};
      _data.edges.removeWhere(
        (e) => !remainingIds.contains(e.fromId) || !remainingIds.contains(e.toId),
      );
      _selectedNodeIds.removeWhere((id) => !remainingIds.contains(id));
    });
    _commitDebounced(immediate: true);
  }

  void _copySelected() {
    if (_selectedNodeIds.isEmpty) return;
    _clipboard = _data.nodes
        .where((n) => _selectedNodeIds.contains(n.id))
        .map((n) => n.cloneWithId(n.id, offsetX: 0, offsetY: 0))
        .toList();
  }

  void _pasteOrDuplicate({bool fromSelected = false}) {
    final src = fromSelected
        ? _data.nodes.where((n) => _selectedNodeIds.contains(n.id)).toList()
        : _clipboard;
    if (src.isEmpty) return;
    final pasted = <CanvasNodeItem>[];
    for (final item in src) {
      final clone = item.cloneWithId(nanoid(8), offsetX: 28, offsetY: 28);
      clone.zIndex = _nextZIndex() + pasted.length;
      pasted.add(clone);
    }
    setState(() {
      _data.nodes.addAll(pasted);
      _selectedNodeIds
        ..clear()
        ..addAll(pasted.map((e) => e.id));
    });
    _commitDebounced(immediate: true);
  }

  void _groupSelected() {
    if (_selectedNodeIds.length < 2) return;
    final gid = 'grp_${nanoid(6)}';
    setState(() {
      for (final n in _data.nodes) {
        if (_selectedNodeIds.contains(n.id)) n.groupId = gid;
      }
    });
    _commitDebounced(immediate: true);
  }

  void _ungroupSelected() {
    if (_selectedNodeIds.isEmpty) return;
    setState(() {
      for (final n in _data.nodes) {
        if (_selectedNodeIds.contains(n.id)) n.groupId = '';
      }
    });
    _commitDebounced(immediate: true);
  }

  void _deleteNode(CanvasNodeItem node) {
    if (node.locked) return;
    setState(() {
      _data.nodes.removeWhere((n) => n.id == node.id);
      _data.edges.removeWhere((e) => e.fromId == node.id || e.toId == node.id);
      _selectedNodeIds.remove(node.id);
      if (_connectSourceId == node.id) _connectSourceId = null;
    });
    _commitDebounced(immediate: true);
  }

  void _hitTestCanvasTap(Offset worldPt) {
    final byId = {for (final n in _data.nodes) n.id: n};
    CanvasEdgeItem? hitEdge;
    double bestDist = 26.0 / _data.zoom;
    for (final e in _data.edges) {
      final a = byId[e.fromId];
      final b = byId[e.toId];
      if (a == null || b == null) continue;
      final mid = Offset(
        (a.x + a.width / 2 + b.x + b.width / 2) / 2,
        (a.y + a.height / 2 + b.y + b.height / 2) / 2,
      );
      final d = (mid - worldPt).distance;
      if (d < bestDist) {
        bestDist = d;
        hitEdge = e;
      }
    }

    setState(() {
      _connectSourceId = null;
      _connectWorldEnd = null;
      _selectedNodeIds.clear();
      _selectedEdgeId = hitEdge?.id;
    });
  }

  void _eraseAt(Offset worldPt) {
    final radius = 18.0 / _data.zoom;
    int removed = 0;
    _data.strokes.removeWhere((s) {
      for (final p in s.points) {
        if ((Offset(p.x, p.y) - worldPt).distance <= radius) {
          removed++;
          return true;
        }
      }
      return false;
    });
    if (removed > 0) {
      setState(() {});
      _commitDebounced();
    }
  }

  Future<void> _editNode(CanvasNodeItem node) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _CanvasNodeEditorDialog(
        node: node,
        currentViewId: widget.currentViewId,
        onSaved: () {
          setState(() {});
          _commitDebounced(immediate: true);
        },
      ),
    );
  }

  Future<void> _editSelectedEdge(CanvasEdgeItem edge) async {
    final ctrl = TextEditingController(text: edge.label);
    var style = edge.arrowStyle;
    var routing = edge.routing;
    final deleted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Connector Options'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Connector label',
                    hintText: 'e.g. depends on, leads to',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<CanvasConnectorArrow>(
                  value: style,
                  decoration: const InputDecoration(labelText: 'Arrow style'),
                  items: CanvasConnectorArrow.values
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => style = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<CanvasEdgeRouting>(
                  value: routing,
                  decoration: const InputDecoration(labelText: 'Routing'),
                  items: CanvasEdgeRouting.values
                      .map(
                        (r) => DropdownMenuItem(value: r, child: Text(r.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => routing = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Delete'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                edge.label = ctrl.text.trim();
                edge.arrowStyle = style;
                edge.routing = routing;
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (!mounted) return;
    setState(() {
      if (deleted == true) {
        _data.edges.removeWhere((e) => e.id == edge.id);
        _selectedEdgeId = null;
      }
    });
    _commitDebounced(immediate: true);
  }

  void _applyLayout(CanvasLayoutMode mode) {
    setState(() {
      _data.layoutMode = mode;
      CanvasAutoLayout.applyLayout(
        mode: mode,
        nodes: _data.nodes,
        edges: _data.edges,
      );
    });
    _commitDebounced(immediate: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final worldViewport = _worldViewport(size);
        final visibleNodes = CanvasAutoLayout.cullVisibleNodes(
          _data.nodes,
          worldViewport,
        )..sort((a, b) => a.zIndex.compareTo(b.zIndex));
        final nodesById = {for (final n in _data.nodes) n.id: n};
        final selectedEdge = _selectedEdgeId == null
            ? null
            : _data.edges.where((e) => e.id == _selectedEdgeId).firstOrNull;
        final isDrawingTool =
            _tool == _CanvasTool.pen || _tool == _CanvasTool.highlighter;

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
            const SingleActivator(
              LogicalKeyboardKey.keyZ,
              control: true,
              shift: true,
            ): _redo,
            const SingleActivator(LogicalKeyboardKey.keyC, control: true):
                _copySelected,
            const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                () => _pasteOrDuplicate(),
            const SingleActivator(LogicalKeyboardKey.keyD, control: true):
                () => _pasteOrDuplicate(fromSelected: true),
            const SingleActivator(LogicalKeyboardKey.delete): _deleteSelected,
          },
          child: Focus(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(widget.isFullscreen ? 0 : 12),
              child: Container(
                color: theme.scaffoldBackgroundColor,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Listener(
                        onPointerSignal: (signal) {
                          if (signal is PointerScrollEvent) {
                            final factor =
                                signal.scrollDelta.dy > 0 ? 0.9 : 1.1;
                            _zoomAt(factor, signal.localPosition, size);
                          }
                        },
                        onPointerHover: (event) {
                          if (_connectSourceId != null) {
                            setState(() {
                              _connectWorldEnd =
                                  _screenToWorld(event.localPosition, size);
                            });
                          }
                        },
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTapUp: (details) {
                            final world =
                                _screenToWorld(details.localPosition, size);
                            _hitTestCanvasTap(world);
                          },
                          onPanStart: (details) {
                            final world =
                                _screenToWorld(details.localPosition, size);
                            if (isDrawingTool) {
                              setState(() {
                                _activeStroke = CanvasStrokeItem(
                                  id: nanoid(8),
                                  colorHex: _penColorHex,
                                  isHighlighter:
                                      _tool == _CanvasTool.highlighter,
                                  points: [CanvasPoint(world.dx, world.dy)],
                                );
                              });
                            } else if (_tool == _CanvasTool.marquee) {
                              setState(() {
                                _marqueeStartWorld = world;
                                _marqueeWorldRect =
                                    Rect.fromPoints(world, world);
                              });
                            } else if (_tool == _CanvasTool.eraser) {
                              _eraseAt(world);
                            }
                          },
                          onPanUpdate: (details) {
                            final world =
                                _screenToWorld(details.localPosition, size);
                            if (isDrawingTool && _activeStroke != null) {
                              setState(() {
                                _activeStroke!.points.add(
                                  CanvasPoint(world.dx, world.dy),
                                );
                              });
                            } else if (_tool == _CanvasTool.marquee &&
                                _marqueeStartWorld != null) {
                              setState(() {
                                _marqueeWorldRect = Rect.fromPoints(
                                  _marqueeStartWorld!,
                                  world,
                                );
                              });
                            } else if (_tool == _CanvasTool.eraser) {
                              _eraseAt(world);
                            } else {
                              setState(() {
                                _data.panX += details.delta.dx;
                                _data.panY += details.delta.dy;
                              });
                            }
                          },
                          onPanEnd: (_) {
                            if (isDrawingTool && _activeStroke != null) {
                              final simplified = CanvasAutoLayout.simplifyRdp(
                                _activeStroke!.points,
                                epsilon: 1.8 / _data.zoom,
                              );
                              setState(() {
                                if (simplified.isNotEmpty) {
                                  _data.strokes.add(
                                    CanvasStrokeItem(
                                      id: _activeStroke!.id,
                                      colorHex: _activeStroke!.colorHex,
                                      strokeWidth: _activeStroke!.strokeWidth,
                                      isHighlighter:
                                          _activeStroke!.isHighlighter,
                                      points: simplified,
                                    ),
                                  );
                                }
                                _activeStroke = null;
                              });
                              _commitDebounced(immediate: true);
                            } else if (_tool == _CanvasTool.marquee &&
                                _marqueeWorldRect != null) {
                              final box = _marqueeWorldRect!;
                              setState(() {
                                _selectedNodeIds
                                  ..clear()
                                  ..addAll(
                                    _data.nodes
                                        .where(
                                          (n) => box.overlaps(
                                            Rect.fromLTWH(
                                              n.x,
                                              n.y,
                                              n.width,
                                              n.height,
                                            ),
                                          ),
                                        )
                                        .map((n) => n.id),
                                  );
                                _marqueeStartWorld = null;
                                _marqueeWorldRect = null;
                                _tool = _CanvasTool.select;
                              });
                            } else {
                              _commitDebounced(recordUndo: false);
                            }
                          },
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: size,
                              painter: InfiniteCanvasPainter(
                                nodesById: nodesById,
                                edges: _data.edges,
                                strokes: _data.strokes,
                                activeStroke: _activeStroke,
                                pan: Offset(_data.panX, _data.panY),
                                zoom: _data.zoom,
                                worldViewport: worldViewport,
                                gridColor: theme.dividerColor.withValues(
                                  alpha: 0.45,
                                ),
                                defaultEdgeColor: theme.colorScheme.primary,
                                labelBgColor: theme.cardColor,
                                labelTextColor:
                                    theme.textTheme.bodyMedium?.color ??
                                        theme.colorScheme.onSurface,
                                selectedEdgeId: _selectedEdgeId,
                                connectingFromNodeId: _connectSourceId,
                                connectingWorldEnd: _connectWorldEnd,
                                verticalGuides: _vGuides,
                                horizontalGuides: _hGuides,
                                marqueeWorldRect: _marqueeWorldRect,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // World-space culled objects sorted by zIndex
                    for (final item in visibleNodes)
                      Positioned(
                        key: ValueKey(item.id),
                        left:
                            size.width / 2 + _data.panX + item.x * _data.zoom,
                        top:
                            size.height / 2 + _data.panY + item.y * _data.zoom,
                        child: Transform.scale(
                          alignment: Alignment.topLeft,
                          scale: _data.zoom,
                          child: CanvasNodeCard(
                            node: item,
                            selected: _selectedNodeIds.contains(item.id),
                            connectSource: item.id == _connectSourceId,
                            editorState: widget.editorState,
                            onTap: () => _handleNodeTap(item),
                            onOpenPopup: () => _editNode(item),
                            onNodeChanged: () => _commitDebounced(),
                            onDragDelta: (screenDelta) {
                              final dx = screenDelta.dx / _data.zoom;
                              final dy = screenDelta.dy / _data.zoom;
                              setState(() {
                                if (_selectedNodeIds.contains(item.id) &&
                                    _selectedNodeIds.length > 1) {
                                  for (final n in _data.nodes) {
                                    if (_selectedNodeIds.contains(n.id) &&
                                        !n.locked) {
                                      n.x += dx;
                                      n.y += dy;
                                    }
                                  }
                                } else {
                                  item.x += dx;
                                  item.y += dy;
                                  final snap = _data.computeSnapAndGuides(item);
                                  _vGuides = snap.verticalGuides;
                                  _hGuides = snap.horizontalGuides;
                                }
                              });
                            },
                            onDragEnd: () {
                              setState(() {
                                if (_selectedNodeIds.length <= 1) {
                                  final snap = _data.computeSnapAndGuides(item);
                                  item.x = snap.x;
                                  item.y = snap.y;
                                }
                                _vGuides = [];
                                _hGuides = [];
                              });
                              _commitDebounced(immediate: true);
                            },
                            onResizeDelta: (align, delta) {
                              final dx = delta.dx / _data.zoom;
                              final dy = delta.dy / _data.zoom;
                              setState(() {
                                if (align.x > 0) {
                                  item.width =
                                      (item.width + dx).clamp(80.0, 1200.0);
                                } else if (align.x < 0) {
                                  final nextW =
                                      (item.width - dx).clamp(80.0, 1200.0);
                                  item.x += item.width - nextW;
                                  item.width = nextW;
                                }
                                if (align.y > 0) {
                                  item.height =
                                      (item.height + dy).clamp(48.0, 1200.0);
                                } else if (align.y < 0) {
                                  final nextH =
                                      (item.height - dy).clamp(48.0, 1200.0);
                                  item.y += item.height - nextH;
                                  item.height = nextH;
                                }
                              });
                              _commitDebounced();
                            },
                            onRotateRad: (dRad) {
                              setState(() => item.rotationRad += dRad);
                              _commitDebounced();
                            },
                            onAddChildInDirection: (dir) =>
                                _addChildFrom(item, dir),
                            onStartConnect: () {
                              setState(() {
                                _connectSourceId = item.id;
                                _connectWorldEnd = Offset(
                                  item.x + item.width / 2,
                                  item.y + item.height / 2,
                                );
                              });
                            },
                            onToggleLock: () {
                              setState(() => item.locked = !item.locked);
                              _commitDebounced(immediate: true);
                            },
                            onBringToFront: () {
                              setState(() => item.zIndex = _nextZIndex());
                              _commitDebounced(immediate: true);
                            },
                            onDelete: () => _deleteNode(item),
                          ),
                        ),
                      ),

                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: _buildFloatingToolbar(theme, size),
                    ),

                    if (selectedEdge != null)
                      Positioned(
                        top: 64,
                        left: 14,
                        child: _buildSelectedEdgeBanner(theme, selectedEdge),
                      ),

                    if (_selectedNodeIds.length > 1)
                      Positioned(
                        top: 64,
                        right: 14,
                        child: _buildMultiSelectBanner(theme),
                      ),

                    if (_connectSourceId != null)
                      Positioned(
                        top: 64,
                        right: 14,
                        child: Material(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Click target object to connect',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () => setState(() {
                                    _connectSourceId = null;
                                    _connectWorldEnd = null;
                                  }),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    Positioned(
                      bottom: 12,
                      left: 12,
                      child: _buildZoomBar(theme, size, visibleNodes.length),
                    ),

                    if (_data.showMinimap)
                      Positioned(
                        bottom: 12,
                        right: 12,
                        child: _buildMinimap(theme, size, worldViewport),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMultiSelectBanner(ThemeData theme) {
    final anyGrouped = _data.nodes
        .any((n) => _selectedNodeIds.contains(n.id) && n.groupId.isNotEmpty);
    return Material(
      elevation: 3,
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${_selectedNodeIds.length} selected',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: anyGrouped ? _ungroupSelected : _groupSelected,
              child: Text(anyGrouped ? 'Ungroup' : 'Group'),
            ),
            TextButton(
              onPressed: () => _pasteOrDuplicate(fromSelected: true),
              child: const Text('Duplicate'),
            ),
            IconButton(
              icon: Icon(
                Icons.delete_outline,
                size: 16,
                color: theme.colorScheme.error,
              ),
              onPressed: _deleteSelected,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingToolbar(ThemeData theme, Size viewportSize) {
    final isDraw = _tool == _CanvasTool.pen || _tool == _CanvasTool.highlighter;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Material(
        elevation: 3,
        color: theme.cardColor.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.75),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ToolBtn(
                tooltip: 'Select & Edit in place (Shift+Click multi-select)',
                icon: Icons.near_me_outlined,
                active: _tool == _CanvasTool.select,
                onTap: () => setState(() => _tool = _CanvasTool.select),
              ),
              _ToolBtn(
                tooltip: 'Box multi-select',
                icon: Icons.select_all_rounded,
                active: _tool == _CanvasTool.marquee,
                onTap: () => setState(() => _tool = _CanvasTool.marquee),
              ),
              _ToolBtn(
                tooltip: 'Pan infinite whiteboard',
                icon: Icons.pan_tool_outlined,
                active: _tool == _CanvasTool.pan,
                onTap: () => setState(() => _tool = _CanvasTool.pan),
              ),
              _ToolBtn(
                tooltip: 'Pen',
                icon: Icons.draw_outlined,
                active: _tool == _CanvasTool.pen,
                onTap: () => setState(() => _tool = _CanvasTool.pen),
              ),
              _ToolBtn(
                tooltip: 'Highlighter',
                icon: Icons.border_color_outlined,
                active: _tool == _CanvasTool.highlighter,
                onTap: () => setState(() => _tool = _CanvasTool.highlighter),
              ),
              _ToolBtn(
                tooltip: 'Eraser',
                icon: Icons.auto_fix_normal_outlined,
                active: _tool == _CanvasTool.eraser,
                onTap: () => setState(() => _tool = _CanvasTool.eraser),
              ),
              if (isDraw) ...[
                const VerticalDivider(width: 10),
                for (final hex in const [
                  '#1A6DC4',
                  '#1B7A43',
                  '#C28E0E',
                  '#C43838',
                  '#63625F',
                ])
                  InkWell(
                    onTap: () => setState(() => _penColorHex = hex),
                    child: Container(
                      width: 15,
                      height: 15,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: parseCanvasHexColor(hex, Colors.blue),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _penColorHex == hex
                              ? theme.colorScheme.onSurface
                              : Colors.grey.withValues(alpha: 0.4),
                          width: _penColorHex == hex ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
              const VerticalDivider(width: 12),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () => _addNode(CanvasCardKind.note),
                icon: const Icon(Icons.note_add_outlined, size: 15),
                label: const Text('Card', style: TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () => _addNode(CanvasCardKind.sticky),
                icon: const Icon(Icons.sticky_note_2_outlined, size: 15),
                label: const Text('Sticky', style: TextStyle(fontSize: 12)),
              ),
              PopupMenuButton<CanvasShapeType>(
                tooltip: 'Insert geometric shape',
                onSelected: (s) => _addNode(CanvasCardKind.shape, shapeType: s),
                itemBuilder: (_) => [
                  for (final s in CanvasShapeType.values)
                    PopupMenuItem(value: s, child: Text(s.label)),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.category_outlined, size: 15),
                      SizedBox(width: 4),
                      Text('Shapes', style: TextStyle(fontSize: 12)),
                      Icon(Icons.arrow_drop_down, size: 16),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<CanvasCardKind>(
                tooltip: 'Embed media, page, database, bookmark, code or math',
                onSelected: (k) => _addNode(k),
                itemBuilder: (_) => [
                  for (final kind in const [
                    CanvasCardKind.pageLink,
                    CanvasCardKind.databaseView,
                    CanvasCardKind.image,
                    CanvasCardKind.audio,
                    CanvasCardKind.video,
                    CanvasCardKind.bookmark,
                    CanvasCardKind.code,
                    CanvasCardKind.equation,
                  ])
                    PopupMenuItem(
                      value: kind,
                      child: Row(
                        children: [
                          Icon(_iconForKind(kind), size: 16),
                          const SizedBox(width: 8),
                          Text(kind.label),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_box_outlined,
                        size: 15,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      const Text('Embed', style: TextStyle(fontSize: 12)),
                      const Icon(Icons.arrow_drop_down, size: 16),
                    ],
                  ),
                ),
              ),
              const VerticalDivider(width: 12),
              PopupMenuButton<CanvasLayoutMode>(
                tooltip: 'Auto-layout nodes',
                onSelected: _applyLayout,
                itemBuilder: (_) => [
                  for (final m in CanvasLayoutMode.values)
                    PopupMenuItem(
                      value: m,
                      child: Row(
                        children: [
                          Icon(
                            m == _data.layoutMode
                                ? Icons.check_rounded
                                : Icons.account_tree_outlined,
                            size: 15,
                          ),
                          const SizedBox(width: 8),
                          Text(m.label),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.account_tree_outlined, size: 15),
                      const SizedBox(width: 4),
                      Text(
                        _data.layoutMode.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      const Icon(Icons.arrow_drop_down, size: 16),
                    ],
                  ),
                ),
              ),
              _ToolBtn(
                tooltip: 'Undo (Ctrl+Z)',
                icon: Icons.undo_rounded,
                active: false,
                onTap: _undo,
              ),
              _ToolBtn(
                tooltip: 'Redo (Ctrl+Shift+Z)',
                icon: Icons.redo_rounded,
                active: false,
                onTap: _redo,
              ),
              _ToolBtn(
                tooltip: _data.snapToGrid ? 'Snap ON' : 'Snap OFF',
                icon: Icons.grid_on_rounded,
                active: _data.snapToGrid,
                onTap: () {
                  setState(() => _data.snapToGrid = !_data.snapToGrid);
                  _commitDebounced(recordUndo: false);
                },
              ),
              _ToolBtn(
                tooltip: _data.showMinimap ? 'Hide minimap' : 'Show minimap',
                icon: Icons.map_outlined,
                active: _data.showMinimap,
                onTap: () {
                  setState(() => _data.showMinimap = !_data.showMinimap);
                  _commitDebounced(recordUndo: false);
                },
              ),
              if (!widget.isFullscreen && widget.onOpenFullscreen != null)
                _ToolBtn(
                  tooltip: 'Fullscreen Whiteboard',
                  icon: Icons.fullscreen_rounded,
                  active: false,
                  onTap: widget.onOpenFullscreen!,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedEdgeBanner(ThemeData theme, CanvasEdgeItem edge) {
    return Material(
      elevation: 3,
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              edge.label.isEmpty
                  ? 'Connector (${edge.routing.label})'
                  : edge.label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => _editSelectedEdge(edge),
              child: const Text('Label / Routing'),
            ),
            IconButton(
              tooltip: 'Delete connector',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 16,
                color: theme.colorScheme.error,
              ),
              onPressed: () {
                setState(() {
                  _data.edges.removeWhere((e) => e.id == edge.id);
                  _selectedEdgeId = null;
                });
                _commitDebounced(immediate: true);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildZoomBar(ThemeData theme, Size size, int visibleCount) {
    return Material(
      elevation: 2,
      color: theme.cardColor.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Zoom out',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.remove_rounded, size: 15),
              onPressed: () => _zoomAt(
                0.85,
                Offset(size.width / 2, size.height / 2),
                size,
              ),
            ),
            InkWell(
              onTap: () {
                setState(() => _data.zoom = 1.0);
                _commitDebounced(recordUndo: false);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '${(_data.zoom * 100).round()}%',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Zoom in',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.add_rounded, size: 15),
              onPressed: () => _zoomAt(
                1.18,
                Offset(size.width / 2, size.height / 2),
                size,
              ),
            ),
            IconButton(
              tooltip: 'Fit all objects in view',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.center_focus_strong_outlined, size: 15),
              onPressed: () => _fitAll(size),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '$visibleCount/${_data.nodes.length}',
                style: TextStyle(fontSize: 11, color: theme.hintColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMinimap(ThemeData theme, Size size, Rect worldViewport) {
    if (_data.nodes.isEmpty) return const SizedBox.shrink();
    return GestureDetector(
      onTapDown: (_) => _fitAll(size),
      child: Container(
        width: 132,
        height: 88,
        decoration: BoxDecoration(
          color: theme.cardColor.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: CustomPaint(
          painter: _MinimapPainter(
            nodes: _data.nodes,
            viewport: worldViewport,
            accentColor: theme.colorScheme.primary,
            nodeColor: theme.hintColor.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }

  IconData _iconForKind(CanvasCardKind kind) {
    return switch (kind) {
      CanvasCardKind.note => Icons.note_outlined,
      CanvasCardKind.sticky => Icons.sticky_note_2_outlined,
      CanvasCardKind.shape => Icons.category_outlined,
      CanvasCardKind.pageLink => Icons.description_outlined,
      CanvasCardKind.databaseView => Icons.table_chart_outlined,
      CanvasCardKind.image => Icons.image_outlined,
      CanvasCardKind.audio => Icons.audiotrack_outlined,
      CanvasCardKind.video => Icons.ondemand_video_outlined,
      CanvasCardKind.bookmark => Icons.public_outlined,
      CanvasCardKind.code => Icons.code_rounded,
      CanvasCardKind.equation => Icons.functions_rounded,
    };
  }
}

class _ToolBtn extends StatelessWidget {
  const _ToolBtn({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: active
                ? theme.colorScheme.primary.withValues(alpha: 0.16)
                : Colors.transparent,
          ),
          child: Icon(
            icon,
            size: 16,
            color: active ? theme.colorScheme.primary : theme.iconTheme.color,
          ),
        ),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  const _MinimapPainter({
    required this.nodes,
    required this.viewport,
    required this.accentColor,
    required this.nodeColor,
  });

  final List<CanvasNodeItem> nodes;
  final Rect viewport;
  final Color accentColor;
  final Color nodeColor;

  @override
  void paint(Canvas canvas, Size size) {
    double minX = viewport.left, minY = viewport.top;
    double maxX = viewport.right, maxY = viewport.bottom;
    for (final n in nodes) {
      minX = math.min(minX, n.x);
      minY = math.min(minY, n.y);
      maxX = math.max(maxX, n.x + n.width);
      maxY = math.max(maxY, n.y + n.height);
    }
    final w = math.max(1.0, maxX - minX);
    final h = math.max(1.0, maxY - minY);
    final scale = math.min((size.width - 12) / w, (size.height - 12) / h);

    Offset toMini(double wx, double wy) => Offset(
          6 + (wx - minX) * scale,
          6 + (wy - minY) * scale,
        );

    final nodePaint = Paint()..color = nodeColor;
    for (final n in nodes) {
      final tl = toMini(n.x, n.y);
      canvas.drawRect(
        Rect.fromLTWH(
          tl.dx,
          tl.dy,
          math.max(3.0, n.width * scale),
          math.max(2.0, n.height * scale),
        ),
        nodePaint,
      );
    }

    final vtl = toMini(viewport.left, viewport.top);
    canvas.drawRect(
      Rect.fromLTWH(
        vtl.dx,
        vtl.dy,
        math.max(6.0, viewport.width * scale),
        math.max(4.0, viewport.height * scale),
      ),
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) => true;
}

class _CanvasNodeEditorDialog extends StatefulWidget {
  const _CanvasNodeEditorDialog({
    required this.node,
    required this.currentViewId,
    required this.onSaved,
  });

  final CanvasNodeItem node;
  final String currentViewId;
  final VoidCallback onSaved;

  @override
  State<_CanvasNodeEditorDialog> createState() =>
      _CanvasNodeEditorDialogState();
}

class _CanvasNodeEditorDialogState extends State<_CanvasNodeEditorDialog> {
  late CanvasCardKind _kind = widget.node.kind;
  late CanvasShapeType _shapeType = widget.node.shapeType;
  late String _colorHex = widget.node.colorHex;
  late String _linkedPageId = widget.node.linkedPageId;
  late String _linkedPageName = widget.node.linkedPageName;
  late String _linkedDbViewId = widget.node.linkedDbViewId;
  late String _linkedDbName = widget.node.linkedDbName;
  late String _imagePath = widget.node.imagePath;
  late double _opacity = widget.node.opacity;

  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.node.title);
  late final TextEditingController _bodyCtrl =
      TextEditingController(text: widget.node.body);
  late final TextEditingController _mediaCtrl =
      TextEditingController(text: widget.node.mediaUrl);
  late final TextEditingController _descCtrl =
      TextEditingController(text: widget.node.bookmarkDescription);
  late final TextEditingController _langCtrl =
      TextEditingController(text: widget.node.codeLanguage);
  late final TextEditingController _eqCtrl =
      TextEditingController(text: widget.node.equationTex);

  List<ViewPB> _pages = [];
  List<ViewPB> _databases = [];

  @override
  void initState() {
    super.initState();
    _loadWorkspaceItems();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _mediaCtrl.dispose();
    _descCtrl.dispose();
    _langCtrl.dispose();
    _eqCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspaceItems() async {
    final allViews = await ViewBackendService.getAllViews()
        .fold<List<ViewPB>>((r) => r.items, (_) => []);
    final metas = await DatabaseEventGetDatabases()
        .send()
        .fold<List<DatabaseMetaPB>>((r) => r.items, (_) => []);
    final dbViewIds = metas.map((m) => m.viewId).toSet();

    if (!mounted) return;
    setState(() {
      _pages = allViews
          .where(
            (v) =>
                v.layout == ViewLayoutPB.Document &&
                v.id != widget.currentViewId,
          )
          .toList();
      _databases = allViews.where((v) => dbViewIds.contains(v.id)).toList();
    });
  }

  Future<void> _pickLocalFile(FileType type) async {
    final res = await getIt<FilePickerService>().pickFiles(
      dialogTitle: 'Select Media File',
      type: type,
    );
    final path = res?.files.firstOrNull?.path;
    if (path != null && mounted) {
      setState(() {
        _imagePath = path;
        _mediaCtrl.text = path;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const colors = [
      '#1A6DC4',
      '#63625F',
      '#1B7A43',
      '#C28E0E',
      '#C43838',
      '#6D597A',
    ];
    return AlertDialog(
      title: const Text('Configure Whiteboard Object'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<CanvasCardKind>(
                value: _kind,
                decoration: const InputDecoration(labelText: 'Object Type'),
                items: CanvasCardKind.values
                    .map((k) => DropdownMenuItem(value: k, child: Text(k.label)))
                    .toList(),
                onChanged: (k) {
                  if (k != null) setState(() => _kind = k);
                },
              ),
              if (_kind == CanvasCardKind.shape) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<CanvasShapeType>(
                  value: _shapeType,
                  decoration: const InputDecoration(labelText: 'Shape Geometry'),
                  items: CanvasShapeType.values
                      .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                      .toList(),
                  onChanged: (s) {
                    if (s != null) setState(() => _shapeType = s);
                  },
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'Title / Text'),
              ),
              if (_kind == CanvasCardKind.note ||
                  _kind == CanvasCardKind.sticky ||
                  _kind == CanvasCardKind.code) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _bodyCtrl,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(labelText: 'Content'),
                ),
              ],
              if (_kind == CanvasCardKind.code) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _langCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Language (dart, html, sql...)'),
                ),
              ],
              if (_kind == CanvasCardKind.equation) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _eqCtrl,
                  decoration: const InputDecoration(labelText: 'LaTeX Equation'),
                ),
              ],
              if (_kind == CanvasCardKind.pageLink) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _pages.any((v) => v.id == _linkedPageId)
                      ? _linkedPageId
                      : null,
                  decoration: const InputDecoration(labelText: 'Linked Page'),
                  items: _pages
                      .map((v) => DropdownMenuItem(value: v.id, child: Text(v.name)))
                      .toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final match = _pages.firstWhere((v) => v.id == id);
                    setState(() {
                      _linkedPageId = id;
                      _linkedPageName = match.name;
                      if (_titleCtrl.text.trim().isEmpty ||
                          _titleCtrl.text == 'Linked Page') {
                        _titleCtrl.text = match.name;
                      }
                    });
                  },
                ),
              ],
              if (_kind == CanvasCardKind.databaseView) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _databases.any((v) => v.id == _linkedDbViewId)
                      ? _linkedDbViewId
                      : null,
                  decoration: const InputDecoration(labelText: 'Embedded Database'),
                  items: _databases
                      .map((v) => DropdownMenuItem(value: v.id, child: Text(v.name)))
                      .toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final match = _databases.firstWhere((v) => v.id == id);
                    setState(() {
                      _linkedDbViewId = id;
                      _linkedDbName = match.name;
                    });
                  },
                ),
              ],
              if (_kind == CanvasCardKind.image ||
                  _kind == CanvasCardKind.audio ||
                  _kind == CanvasCardKind.video ||
                  _kind == CanvasCardKind.bookmark) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _mediaCtrl,
                        decoration: const InputDecoration(
                          labelText: 'URL or local file path',
                        ),
                      ),
                    ),
                    if (_kind != CanvasCardKind.bookmark)
                      IconButton(
                        tooltip: 'Choose file',
                        icon: const Icon(Icons.folder_open),
                        onPressed: () => _pickLocalFile(
                          _kind == CanvasCardKind.image
                              ? FileType.image
                              : _kind == CanvasCardKind.audio
                                  ? FileType.audio
                                  : FileType.video,
                        ),
                      ),
                  ],
                ),
              ],
              if (_kind == CanvasCardKind.bookmark) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(labelText: 'Bookmark Summary'),
                ),
              ],
              const SizedBox(height: 12),
              Text('Opacity: ${(_opacity * 100).round()}%'),
              Slider(
                value: _opacity,
                min: 0.2,
                onChanged: (v) => setState(() => _opacity = v),
              ),
              Wrap(
                spacing: 8,
                children: colors
                    .map(
                      (hex) => GestureDetector(
                        onTap: () => setState(() => _colorHex = hex),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: parseCanvasHexColor(hex, Colors.blue),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _colorHex == hex
                                  ? Colors.black87
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            widget.node.kind = _kind;
            widget.node.shapeType = _shapeType;
            widget.node.title = _titleCtrl.text.trim();
            widget.node.body = _bodyCtrl.text;
            widget.node.mediaUrl = _mediaCtrl.text.trim();
            widget.node.bookmarkDescription = _descCtrl.text.trim();
            widget.node.codeLanguage = _langCtrl.text.trim();
            widget.node.equationTex = _eqCtrl.text.trim();
            widget.node.colorHex = _colorHex;
            widget.node.opacity = _opacity;
            widget.node.linkedPageId = _linkedPageId;
            widget.node.linkedPageName = _linkedPageName;
            widget.node.linkedDbViewId = _linkedDbViewId;
            widget.node.linkedDbName = _linkedDbName;
            widget.node.imagePath = _imagePath;
            widget.onSaved();
            Navigator.of(context).pop();
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
