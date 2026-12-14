import 'dart:convert';
import 'dart:math' as math;

enum CanvasCardKind {
  note('note', 'Note Card'),
  pageLink('pageLink', 'Page Link'),
  databaseView('databaseView', 'Database View'),
  image('image', 'Image'),
  code('code', 'Code'),
  equation('equation', 'Equation');

  const CanvasCardKind(this.key, this.label);
  final String key;
  final String label;

  static CanvasCardKind fromKey(String? raw) {
    return CanvasCardKind.values.firstWhere(
      (k) => k.key == raw,
      orElse: () => CanvasCardKind.note,
    );
  }
}

enum CanvasConnectorArrow {
  arrow('arrow', 'Arrow →'),
  bidirectional('bidirectional', 'Two-way ↔'),
  dashed('dashed', 'Dashed ⇢'),
  line('line', 'Line —');

  const CanvasConnectorArrow(this.key, this.label);
  final String key;
  final String label;

  static CanvasConnectorArrow fromKey(String? raw) {
    return CanvasConnectorArrow.values.firstWhere(
      (k) => k.key == raw,
      orElse: () => CanvasConnectorArrow.arrow,
    );
  }
}

enum CanvasLayoutMode {
  freeform('freeform', 'Freeform'),
  treeRight('treeRight', 'Tree →'),
  treeDown('treeDown', 'Tree ↓'),
  radial('radial', 'Radial');

  const CanvasLayoutMode(this.key, this.label);
  final String key;
  final String label;

  static CanvasLayoutMode fromKey(String? raw) {
    return CanvasLayoutMode.values.firstWhere(
      (m) => m.key == raw,
      orElse: () => CanvasLayoutMode.freeform,
    );
  }
}

class CanvasPoint {
  const CanvasPoint(this.x, this.y);

  factory CanvasPoint.fromJson(Map<String, dynamic> json) => CanvasPoint(
        (json['x'] as num?)?.toDouble() ?? 0.0,
        (json['y'] as num?)?.toDouble() ?? 0.0,
      );

  final double x;
  final double y;

  Map<String, dynamic> toJson() => {'x': x, 'y': y};
}

class CanvasStrokeItem {
  CanvasStrokeItem({
    required this.id,
    required this.points,
    this.colorHex = '#2383E2',
    this.strokeWidth = 2.5,
  });

  factory CanvasStrokeItem.fromJson(Map<String, dynamic> json) {
    final pts = (json['points'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CanvasPoint.fromJson)
        .toList();
    return CanvasStrokeItem(
      id: json['id']?.toString() ?? '',
      points: pts,
      colorHex: json['colorHex']?.toString() ?? '#2383E2',
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 2.5,
    );
  }

  final String id;
  final List<CanvasPoint> points;
  String colorHex;
  double strokeWidth;

  (double minX, double minY, double maxX, double maxY) get bounds {
    if (points.isEmpty) return (0, 0, 0, 0);
    double minX = points.first.x;
    double minY = points.first.y;
    double maxX = minX;
    double maxY = minY;
    for (final p in points) {
      if (p.x < minX) minX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.x > maxX) maxX = p.x;
      if (p.y > maxY) maxY = p.y;
    }
    return (minX, minY, maxX, maxY);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'points': points.map((p) => p.toJson()).toList(),
        'colorHex': colorHex,
        'strokeWidth': strokeWidth,
      };
}

class CanvasNodeItem {
  CanvasNodeItem({
    required this.id,
    this.kind = CanvasCardKind.note,
    required this.title,
    this.body = '',
    this.doc = '',
    required this.x,
    required this.y,
    this.width = 236,
    this.height = 112,
    this.colorHex = '#2383E2',
    this.shape = 'card',
    this.linkedPageId = '',
    this.linkedPageName = '',
    this.linkedDbViewId = '',
    this.linkedDbName = '',
    this.imagePath = '',
    this.codeLanguage = 'dart',
    this.equationTex = 'E = mc^2',
    this.collapsed = false,
  });

  factory CanvasNodeItem.fromJson(Map<String, dynamic> json) {
    final legacyText = json['text']?.toString();
    final legacySubtitle = json['subtitle']?.toString() ?? '';
    final explicitTitle = json['title']?.toString();
    final explicitBody = json['body']?.toString();
    final linkedPageId = json['linkedPageId']?.toString() ?? '';
    final explicitKind = json['kind']?.toString();
    final rawDoc = json['doc']?.toString() ?? '';

    final kind = explicitKind != null
        ? CanvasCardKind.fromKey(explicitKind)
        : (linkedPageId.isNotEmpty && legacySubtitle.isEmpty && rawDoc.isEmpty)
            ? CanvasCardKind.pageLink
            : CanvasCardKind.note;

    final bodyText = explicitBody ??
        (legacySubtitle.isNotEmpty
            ? legacySubtitle
            : _extractPlainTextFromDoc(rawDoc));

    return CanvasNodeItem(
      id: json['id']?.toString() ?? '',
      kind: kind,
      title: explicitTitle ?? legacyText ?? 'Idea',
      body: bodyText,
      doc: rawDoc,
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      width: ((json['width'] as num?)?.toDouble() ?? 236.0).clamp(140.0, 900.0),
      height:
          ((json['height'] as num?)?.toDouble() ?? 112.0).clamp(64.0, 900.0),
      colorHex: json['colorHex']?.toString() ?? '#2383E2',
      shape: json['shape']?.toString() ?? 'card',
      linkedPageId: linkedPageId,
      linkedPageName: json['linkedPageName']?.toString() ?? '',
      linkedDbViewId: json['linkedDbViewId']?.toString() ?? '',
      linkedDbName: json['linkedDbName']?.toString() ?? '',
      imagePath: json['imagePath']?.toString() ?? '',
      codeLanguage: json['codeLanguage']?.toString() ?? 'dart',
      equationTex: json['equationTex']?.toString() ?? 'E = mc^2',
      collapsed: json['collapsed'] == true,
    );
  }

  static String _extractPlainTextFromDoc(String rawDoc) {
    if (rawDoc.isEmpty) return '';
    try {
      final decoded = jsonDecode(rawDoc);
      final buf = StringBuffer();
      void visit(dynamic node) {
        if (node is Map) {
          final data = node['data'] as Map?;
          final delta = data?['delta'] as List?;
          if (delta != null) {
            for (final op in delta) {
              if (op is Map && op['insert'] is String) {
                buf.write(op['insert']);
              }
            }
            buf.write('\n');
          }
          final children = node['children'] as List?;
          if (children != null) {
            for (final c in children) {
              visit(c);
            }
          }
        }
      }

      if (decoded is Map) visit(decoded['document']);
      return buf.toString().trim();
    } catch (_) {
      return '';
    }
  }

  final String id;
  CanvasCardKind kind;
  String title;
  String body;
  String doc;
  double x;
  double y;
  double width;
  double height;
  String colorHex;
  String shape;
  String linkedPageId;
  String linkedPageName;
  String linkedDbViewId;
  String linkedDbName;
  String imagePath;
  String codeLanguage;
  String equationTex;
  bool collapsed;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.key,
        'title': title,
        'body': body,
        if (doc.isNotEmpty) 'doc': doc,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'colorHex': colorHex,
        'shape': shape,
        if (linkedPageId.isNotEmpty) 'linkedPageId': linkedPageId,
        if (linkedPageName.isNotEmpty) 'linkedPageName': linkedPageName,
        if (linkedDbViewId.isNotEmpty) 'linkedDbViewId': linkedDbViewId,
        if (linkedDbName.isNotEmpty) 'linkedDbName': linkedDbName,
        if (imagePath.isNotEmpty) 'imagePath': imagePath,
        if (kind == CanvasCardKind.code) 'codeLanguage': codeLanguage,
        if (kind == CanvasCardKind.equation) 'equationTex': equationTex,
        if (collapsed) 'collapsed': collapsed,
      };
}

class CanvasEdgeItem {
  CanvasEdgeItem({
    required this.id,
    required this.fromId,
    required this.toId,
    this.label = '',
    this.arrowStyle = CanvasConnectorArrow.arrow,
    this.colorHex = '',
  });

  factory CanvasEdgeItem.fromJson(Map<String, dynamic> json) {
    return CanvasEdgeItem(
      id: json['id']?.toString() ?? '',
      fromId: json['fromId']?.toString() ?? '',
      toId: json['toId']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      arrowStyle: CanvasConnectorArrow.fromKey(json['arrowStyle']?.toString()),
      colorHex: json['colorHex']?.toString() ?? '',
    );
  }

  final String id;
  final String fromId;
  final String toId;
  String label;
  CanvasConnectorArrow arrowStyle;
  String colorHex;

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromId': fromId,
        'toId': toId,
        if (label.isNotEmpty) 'label': label,
        'arrowStyle': arrowStyle.key,
        if (colorHex.isNotEmpty) 'colorHex': colorHex,
      };
}

/// Complete Infinite Canvas + Mind Map document payload, backwards-compatible
/// with legacy v1 [MindMapData] blocks (`{title, nodes, edges}`).
class InfiniteCanvasData {
  InfiniteCanvasData({
    this.version = 2,
    required this.title,
    this.layoutMode = CanvasLayoutMode.freeform,
    this.panX = 0.0,
    this.panY = 0.0,
    this.zoom = 1.0,
    this.snapToGrid = true,
    this.showMinimap = true,
    required this.nodes,
    required this.edges,
    List<CanvasStrokeItem>? strokes,
  }) : strokes = strokes ?? [];

  factory InfiniteCanvasData.starter() {
    return InfiniteCanvasData(
      title: 'Infinite Mind Map & Canvas',
      nodes: [
        CanvasNodeItem(
          id: 'root',
          title: 'Central Topic',
          body: 'Double-click to edit, pan anywhere, or use + handles on any card to branch.',
          x: -118,
          y: -56,
          shape: 'pill',
        ),
        CanvasNodeItem(
          id: 'b1',
          title: 'Key Concept',
          body: 'Auto-layout organizes trees or radial maps cleanly.',
          x: 200,
          y: -170,
          colorHex: '#10B981',
        ),
        CanvasNodeItem(
          id: 'b2',
          kind: CanvasCardKind.code,
          title: 'Algorithm Snippet',
          body: 'void connect(Node a, Node b) => canvas.link(a, b);',
          x: 200,
          y: -10,
          colorHex: '#8B5CF6',
        ),
        CanvasNodeItem(
          id: 'b3',
          kind: CanvasCardKind.equation,
          title: 'Complexity',
          body: 'Viewport culling',
          equationTex: r'O(|V_{\text{visible}}| + |E_{\text{visible}}|)',
          x: 200,
          y: 150,
          colorHex: '#F59E0B',
        ),
      ],
      edges: [
        CanvasEdgeItem(id: 'e1', fromId: 'root', toId: 'b1', label: 'idea'),
        CanvasEdgeItem(id: 'e2', fromId: 'root', toId: 'b2'),
        CanvasEdgeItem(
          id: 'e3',
          fromId: 'root',
          toId: 'b3',
          arrowStyle: CanvasConnectorArrow.dashed,
        ),
      ],
    );
  }

  factory InfiniteCanvasData.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return InfiniteCanvasData.starter();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final rawVersion = (map['version'] as num?)?.toInt() ?? 1;
      final nodes = ((map['nodes'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CanvasNodeItem.fromJson)
          .toList();
      final edges = ((map['edges'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CanvasEdgeItem.fromJson)
          .toList();
      final strokes = ((map['strokes'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CanvasStrokeItem.fromJson)
          .toList();
      if (nodes.isEmpty && strokes.isEmpty) {
        return InfiniteCanvasData.starter();
      }
      // Center legacy v1 nodes neatly around origin on first migration
      if (rawVersion < 2 && nodes.isNotEmpty) {
        double avgX = 0, avgY = 0;
        for (final n in nodes) {
          avgX += n.x;
          avgY += n.y;
        }
        avgX /= nodes.length;
        avgY /= nodes.length;
        for (final n in nodes) {
          n.x -= avgX;
          n.y -= avgY;
        }
      }
      return InfiniteCanvasData(
        version: math.max(rawVersion, 2),
        title: map['title']?.toString() ?? 'Infinite Canvas',
        layoutMode: CanvasLayoutMode.fromKey(map['layoutMode']?.toString()),
        panX: (map['panX'] as num?)?.toDouble() ?? 0.0,
        panY: (map['panY'] as num?)?.toDouble() ?? 0.0,
        zoom: ((map['zoom'] as num?)?.toDouble() ?? 1.0).clamp(0.15, 3.0),
        snapToGrid: map['snapToGrid'] != false,
        showMinimap: map['showMinimap'] != false,
        nodes: nodes,
        edges: edges,
        strokes: strokes,
      );
    } catch (_) {
      return InfiniteCanvasData.starter();
    }
  }

  int version;
  String title;
  CanvasLayoutMode layoutMode;
  double panX;
  double panY;
  double zoom;
  bool snapToGrid;
  bool showMinimap;
  List<CanvasNodeItem> nodes;
  List<CanvasEdgeItem> edges;
  List<CanvasStrokeItem> strokes;

  Map<String, dynamic> toJson() => {
        'version': version,
        'title': title,
        'layoutMode': layoutMode.key,
        'panX': panX,
        'panY': panY,
        'zoom': zoom,
        'snapToGrid': snapToGrid,
        'showMinimap': showMinimap,
        'nodes': nodes.map((e) => e.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
        'strokes': strokes.map((s) => s.toJson()).toList(),
      };
}
