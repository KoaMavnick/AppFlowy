import 'dart:async';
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
import 'package:nanoid/nanoid.dart';

enum _CanvasTool {
  select,
  pan,
  pen,
  eraser,
}

/// Interactive Infinite Canvas & Mind Map widget featuring pan/zoom navigation,
/// viewport node culling, labeled multi-style connectors, freehand drawing
/// with RDP smoothing, embeddable cards, and Tree/Radial/Freeform layouts.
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
  String? _selectedNodeId;
  String? _selectedEdgeId;
  String? _connectSourceId;
  Offset? _connectWorldEnd;
  CanvasStrokeItem? _activeStroke;
  String _penColorHex = '#2383E2';
  Timer? _saveDebounce;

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

  void _commitDebounced({bool immediate = false}) {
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
      _data.panX = focalLocal.dx - viewportSize.width / 2 - beforeWorld.dx * nextZoom;
      _data.panY = focalLocal.dy - viewportSize.height / 2 - beforeWorld.dy * nextZoom;
    });
    _commitDebounced();
  }

  void _fitAll(Size viewportSize) {
    if (_data.nodes.isEmpty) {
      setState(() {
        _data.panX = 0;
        _data.panY = 0;
        _data.zoom = 1.0;
      });
      _commitDebounced();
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
    _commitDebounced();
  }

  void _addNode(CanvasCardKind kind, {Offset? worldCenter}) {
    final center = worldCenter ??
        Offset(
          -_data.panX / _data.zoom,
          -_data.panY / _data.zoom,
        );
    final jitter = (_data.nodes.length % 5) * 18.0;
    final item = CanvasNodeItem(
      id: nanoid(8),
      kind: kind,
      title: switch (kind) {
        CanvasCardKind.note => 'New Note',
        CanvasCardKind.pageLink => 'Linked Page',
        CanvasCardKind.databaseView => 'Database View',
        CanvasCardKind.image => 'Image',
        CanvasCardKind.code => 'Code Snippet',
        CanvasCardKind.equation => 'Equation',
      },
      body: kind == CanvasCardKind.code ? '// code here' : '',
      x: center.dx - 118 + jitter,
      y: center.dy - 56 + jitter,
      height: kind == CanvasCardKind.image || kind == CanvasCardKind.databaseView
          ? 148
          : 112,
    );
    setState(() {
      _data.nodes.add(item);
      _selectedNodeId = item.id;
      _selectedEdgeId = null;
      _tool = _CanvasTool.select;
    });
    _commitDebounced(immediate: true);
    if (kind != CanvasCardKind.note) {
      _editNode(item);
    }
  }

  void _addChildFrom(CanvasNodeItem source, Offset dir) {
    const gapX = 290.0;
    const gapY = 175.0;
    final newNode = CanvasNodeItem(
      id: nanoid(8),
      title: 'Branch Idea',
      body: 'Double-click to edit',
      x: source.x + dir.dx * gapX,
      y: source.y + dir.dy * gapY,
      colorHex: source.colorHex,
    );
    final edge = CanvasEdgeItem(
      id: nanoid(8),
      fromId: source.id,
      toId: newNode.id,
    );
    setState(() {
      _data.nodes.add(newNode);
      _data.edges.add(edge);
      _selectedNodeId = newNode.id;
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
        _selectedNodeId = node.id;
      });
      return;
    }

    setState(() {
      _selectedNodeId = node.id;
      _selectedEdgeId = null;
    });
  }

  void _deleteNode(CanvasNodeItem node) {
    setState(() {
      _data.nodes.removeWhere((n) => n.id == node.id);
      _data.edges.removeWhere((e) => e.fromId == node.id || e.toId == node.id);
      if (_selectedNodeId == node.id) _selectedNodeId = null;
      if (_connectSourceId == node.id) _connectSourceId = null;
    });
    _commitDebounced(immediate: true);
  }

  void _hitTestCanvasTap(Offset worldPt) {
    // Hit test edge midpoints first so users can label/style/delete edges directly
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
      _selectedNodeId = null;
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
        );
        final nodesById = {for (final n in _data.nodes) n.id: n};
        final selectedEdge = _selectedEdgeId == null
            ? null
            : _data.edges.where((e) => e.id == _selectedEdgeId).firstOrNull;

        return ClipRRect(
          borderRadius: BorderRadius.circular(widget.isFullscreen ? 0 : 12),
          child: Container(
            color: theme.scaffoldBackgroundColor,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    onPointerSignal: (signal) {
                      if (signal is PointerScrollEvent) {
                        final factor = signal.scrollDelta.dy > 0 ? 0.9 : 1.1;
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
                        final world = _screenToWorld(details.localPosition, size);
                        _hitTestCanvasTap(world);
                      },
                      onPanStart: (details) {
                        final world = _screenToWorld(details.localPosition, size);
                        if (_tool == _CanvasTool.pen) {
                          setState(() {
                            _activeStroke = CanvasStrokeItem(
                              id: nanoid(8),
                              colorHex: _penColorHex,
                              points: [CanvasPoint(world.dx, world.dy)],
                            );
                          });
                        } else if (_tool == _CanvasTool.eraser) {
                          _eraseAt(world);
                        }
                      },
                      onPanUpdate: (details) {
                        final world = _screenToWorld(details.localPosition, size);
                        if (_tool == _CanvasTool.pen && _activeStroke != null) {
                          setState(() {
                            _activeStroke!.points.add(
                              CanvasPoint(world.dx, world.dy),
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
                        if (_tool == _CanvasTool.pen && _activeStroke != null) {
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
                                  points: simplified,
                                ),
                              );
                            }
                            _activeStroke = null;
                          });
                          _commitDebounced(immediate: true);
                        } else {
                          _commitDebounced();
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
                            gridColor:
                                theme.dividerColor.withValues(alpha: 0.45),
                            defaultEdgeColor: theme.colorScheme.primary,
                            labelBgColor: theme.cardColor,
                            labelTextColor:
                                theme.textTheme.bodyMedium?.color ??
                                    theme.colorScheme.onSurface,
                            selectedEdgeId: _selectedEdgeId,
                            connectingFromNodeId: _connectSourceId,
                            connectingWorldEnd: _connectWorldEnd,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // World-space culled nodes layer transformed symmetrically
                for (final item in visibleNodes)
                  Positioned(
                    key: ValueKey(item.id),
                    left: size.width / 2 + _data.panX + item.x * _data.zoom,
                    top: size.height / 2 + _data.panY + item.y * _data.zoom,
                    child: Transform.scale(
                      alignment: Alignment.topLeft,
                      scale: _data.zoom,
                      child: CanvasNodeCard(
                        node: item,
                        selected: item.id == _selectedNodeId,
                        connectSource: item.id == _connectSourceId,
                        editorState: widget.editorState,
                        onTap: () => _handleNodeTap(item),
                        onDoubleTap: () => _editNode(item),
                        onDragDelta: (screenDelta) {
                          setState(() {
                            item.x += screenDelta.dx / _data.zoom;
                            item.y += screenDelta.dy / _data.zoom;
                          });
                        },
                        onDragEnd: () {
                          if (_data.snapToGrid) {
                            setState(() {
                              item.x = (item.x / 16.0).round() * 16.0;
                              item.y = (item.y / 16.0).round() * 16.0;
                            });
                          }
                          _commitDebounced(immediate: true);
                        },
                        onAddChildInDirection: (dir) => _addChildFrom(item, dir),
                        onStartConnect: () {
                          setState(() {
                            _connectSourceId = item.id;
                            _connectWorldEnd = Offset(
                              item.x + item.width / 2,
                              item.y + item.height / 2,
                            );
                          });
                        },
                        onDelete: () => _deleteNode(item),
                      ),
                    ),
                  ),

                // Top floating toolbar
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: _buildFloatingToolbar(theme, size),
                ),

                // Selected Edge inspector pill
                if (selectedEdge != null)
                  Positioned(
                    top: 64,
                    left: 14,
                    child: _buildSelectedEdgeBanner(theme, selectedEdge),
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
                              'Click target card to connect',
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

                // Bottom-left node counter + zoom controls
                Positioned(
                  bottom: 12,
                  left: 12,
                  child: _buildZoomBar(theme, size, visibleNodes.length),
                ),

                // Bottom-right live minimap
                if (_data.showMinimap)
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: _buildMinimap(theme, size, worldViewport),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFloatingToolbar(ThemeData theme, Size viewportSize) {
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
                tooltip: 'Select & Move cards',
                icon: Icons.near_me_outlined,
                active: _tool == _CanvasTool.select,
                onTap: () => setState(() => _tool = _CanvasTool.select),
              ),
              _ToolBtn(
                tooltip: 'Pan infinite canvas',
                icon: Icons.pan_tool_outlined,
                active: _tool == _CanvasTool.pan,
                onTap: () => setState(() => _tool = _CanvasTool.pan),
              ),
              _ToolBtn(
                tooltip: 'Freehand Pen',
                icon: Icons.draw_outlined,
                active: _tool == _CanvasTool.pen,
                onTap: () => setState(() => _tool = _CanvasTool.pen),
              ),
              _ToolBtn(
                tooltip: 'Erase strokes',
                icon: Icons.auto_fix_normal_outlined,
                active: _tool == _CanvasTool.eraser,
                onTap: () => setState(() => _tool = _CanvasTool.eraser),
              ),
              if (_tool == _CanvasTool.pen) ...[
                const VerticalDivider(width: 12),
                for (final hex in const ['#2383E2', '#10B981', '#F59E0B', '#EF4444', '#EBEBEB'])
                  InkWell(
                    onTap: () => setState(() => _penColorHex = hex),
                    child: Container(
                      width: 16,
                      height: 16,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: parseCanvasHexColor(hex, Colors.blue),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _penColorHex == hex
                              ? theme.colorScheme.primary
                              : Colors.grey.withValues(alpha: 0.4),
                          width: _penColorHex == hex ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
              const VerticalDivider(width: 14),
              PopupMenuButton<CanvasCardKind>(
                tooltip: 'Add card to canvas',
                onSelected: (k) => _addNode(k),
                itemBuilder: (_) => [
                  for (final kind in CanvasCardKind.values)
                    PopupMenuItem(
                      value: kind,
                      child: Row(
                        children: [
                          Icon(_iconForKind(kind), size: 17),
                          const SizedBox(width: 8),
                          Text(kind.label),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_box_outlined,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 5),
                      const Text(
                        'Add Card',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    ],
                  ),
                ),
              ),
              const VerticalDivider(width: 14),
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
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Text(m.label),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.account_tree_outlined, size: 16),
                      const SizedBox(width: 5),
                      Text(
                        _data.layoutMode.label,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    ],
                  ),
                ),
              ),
              _ToolBtn(
                tooltip: _data.snapToGrid ? 'Snap to grid: ON' : 'Snap to grid: OFF',
                icon: Icons.grid_on_rounded,
                active: _data.snapToGrid,
                onTap: () {
                  setState(() => _data.snapToGrid = !_data.snapToGrid);
                  _commitDebounced();
                },
              ),
              if (!widget.isFullscreen && widget.onOpenFullscreen != null)
                _ToolBtn(
                  tooltip: 'Open Fullscreen Canvas',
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
              edge.label.isEmpty ? 'Connector' : edge.label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => _editSelectedEdge(edge),
              child: const Text('Label / Style'),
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
                _commitDebounced();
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
              tooltip: 'Fit all nodes in view',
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
    return Container(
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
    );
  }

  IconData _iconForKind(CanvasCardKind kind) {
    return switch (kind) {
      CanvasCardKind.note => Icons.sticky_note_2_outlined,
      CanvasCardKind.pageLink => Icons.description_outlined,
      CanvasCardKind.databaseView => Icons.table_chart_outlined,
      CanvasCardKind.image => Icons.image_outlined,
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
            color: active
                ? theme.colorScheme.primary
                : theme.iconTheme.color,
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
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.node.title);
  late final TextEditingController _bodyCtrl =
      TextEditingController(text: widget.node.body);
  late final TextEditingController _langCtrl =
      TextEditingController(text: widget.node.codeLanguage);
  late final TextEditingController _eqCtrl =
      TextEditingController(text: widget.node.equationTex);
  late String _colorHex = widget.node.colorHex;
  late String _shape = widget.node.shape;
  late String _linkedPageId = widget.node.linkedPageId;
  late String _linkedPageName = widget.node.linkedPageName;
  late String _linkedDbViewId = widget.node.linkedDbViewId;
  late String _linkedDbName = widget.node.linkedDbName;
  late String _imagePath = widget.node.imagePath;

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

  Future<void> _pickLocalImage() async {
    final res = await getIt<FilePickerService>().pickFiles(
      dialogTitle: 'Select Image for Canvas Card',
      type: FileType.image,
    );
    final path = res?.files.firstOrNull?.path;
    if (path != null && mounted) {
      setState(() => _imagePath = path);
    }
  }

  @override
  Widget build(BuildContext context) {
    const colors = [
      '#2383E2',
      '#10B981',
      '#8B5CF6',
      '#F59E0B',
      '#EF4444',
      '#EC4899',
    ];
    return AlertDialog(
      title: const Text('Edit Canvas Card'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<CanvasCardKind>(
                      value: _kind,
                      decoration: const InputDecoration(labelText: 'Card Type'),
                      items: CanvasCardKind.values
                          .map(
                            (k) => DropdownMenuItem(
                              value: k,
                              child: Text(k.label),
                            ),
                          )
                          .toList(),
                      onChanged: (k) {
                        if (k != null) setState(() => _kind = k);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: DropdownButtonFormField<String>(
                      value: _shape == 'pill' ? 'pill' : 'card',
                      decoration: const InputDecoration(labelText: 'Shape'),
                      items: const [
                        DropdownMenuItem(value: 'card', child: Text('Card')),
                        DropdownMenuItem(value: 'pill', child: Text('Pill')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _shape = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 10),
              if (_kind == CanvasCardKind.note ||
                  _kind == CanvasCardKind.pageLink)
                TextField(
                  controller: _bodyCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Notes / Description',
                    border: OutlineInputBorder(),
                  ),
                ),
              if (_kind == CanvasCardKind.code) ...[
                TextField(
                  controller: _langCtrl,
                  decoration: const InputDecoration(labelText: 'Language'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _bodyCtrl,
                  maxLines: 5,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Code snippet',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_kind == CanvasCardKind.equation)
                TextField(
                  controller: _eqCtrl,
                  decoration: const InputDecoration(
                    labelText: 'LaTeX Equation',
                    hintText: r'\sum_{i=1}^{n} x_i',
                  ),
                ),
              if (_kind == CanvasCardKind.image) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _imagePath.isEmpty ? 'No image selected' : _imagePath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _pickLocalImage,
                      child: const Text('Choose Image'),
                    ),
                  ],
                ),
              ],
              if (_kind == CanvasCardKind.pageLink ||
                  _kind == CanvasCardKind.note) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _pages.any((p) => p.id == _linkedPageId)
                      ? _linkedPageId
                      : null,
                  decoration:
                      const InputDecoration(labelText: 'Link to Page (optional)'),
                  items: _pages
                      .map(
                        (p) => DropdownMenuItem(
                          value: p.id,
                          child: Text(p.name.isEmpty ? 'Untitled' : p.name),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    final found = _pages.firstWhere((p) => p.id == v);
                    setState(() {
                      _linkedPageId = v;
                      _linkedPageName = found.name;
                      if (_titleCtrl.text.trim().isEmpty ||
                          _titleCtrl.text == 'Linked Page') {
                        _titleCtrl.text = found.name;
                      }
                    });
                  },
                ),
              ],
              if (_kind == CanvasCardKind.databaseView) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _databases.any((d) => d.id == _linkedDbViewId)
                      ? _linkedDbViewId
                      : null,
                  decoration: const InputDecoration(labelText: 'Database'),
                  items: _databases
                      .map(
                        (d) => DropdownMenuItem(
                          value: d.id,
                          child: Text(
                            d.name.isEmpty ? 'Untitled Database' : d.name,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    final found = _databases.firstWhere((d) => d.id == v);
                    setState(() {
                      _linkedDbViewId = v;
                      _linkedDbName = found.name;
                      _titleCtrl.text = found.name;
                    });
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Accent:', style: TextStyle(fontSize: 12.5)),
                  const SizedBox(width: 10),
                  for (final hex in colors)
                    InkWell(
                      onTap: () => setState(() => _colorHex = hex),
                      child: Container(
                        width: 22,
                        height: 22,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: parseCanvasHexColor(hex, Colors.blue),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _colorHex == hex
                                ? Colors.white
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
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
            widget.node.title = _titleCtrl.text.trim();
            widget.node.body = _bodyCtrl.text;
            widget.node.codeLanguage = _langCtrl.text.trim();
            widget.node.equationTex = _eqCtrl.text.trim();
            widget.node.colorHex = _colorHex;
            widget.node.shape = _shape;
            widget.node.linkedPageId = _linkedPageId;
            widget.node.linkedPageName = _linkedPageName;
            widget.node.linkedDbViewId = _linkedDbViewId;
            widget.node.linkedDbName = _linkedDbName;
            widget.node.imagePath = _imagePath;
            widget.onSaved();
            Navigator.of(context).pop();
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
