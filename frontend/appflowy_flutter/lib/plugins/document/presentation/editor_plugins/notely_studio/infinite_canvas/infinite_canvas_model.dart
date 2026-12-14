import 'dart:convert';
import 'dart:math' as math;

enum CanvasCardKind {
  note('note', 'Note Card'),
  sticky('sticky', 'Sticky Note'),
  shape('shape', 'Shape'),
  pageLink('pageLink', 'Page Link'),
  databaseView('databaseView', 'Database View'),
  image('image', 'Image'),
  audio('audio', 'Audio'),
  video('video', 'Video'),
  bookmark('bookmark', 'Web Bookmark'),
  code('code', 'Code / HTML'),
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

enum CanvasShapeType {
  rectangle('rectangle', 'Rectangle'),
  roundedRect('roundedRect', 'Rounded Rect'),
  ellipse('ellipse', 'Circle / Ellipse'),
  diamond('diamond', 'Diamond'),
  triangle('triangle', 'Triangle'),
  line('line', 'Line'),
  arrow('arrow', 'Arrow'),
  star('star', 'Star');

  const CanvasShapeType(this.key, this.label);
  final String key;
  final String label;

  static CanvasShapeType fromKey(String? raw) {
    return CanvasShapeType.values.firstWhere(
      (s) => s.key == raw,
      orElse: () => CanvasShapeType.roundedRect,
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

enum CanvasEdgeRouting {
  curved('curved', 'Curved'),
  straight('straight', 'Straight'),
  elbow('elbow', 'Elbow');

  const CanvasEdgeRouting(this.key, this.label);
  final String key;
  final String label;

  static CanvasEdgeRouting fromKey(String? raw) {
    return CanvasEdgeRouting.values.firstWhere(
      (r) => r.key == raw,
      orElse: () => CanvasEdgeRouting.curved,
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
    this.colorHex = '#1A6DC4',
    this.strokeWidth = 2.5,
    this.isHighlighter = false,
  });

  factory CanvasStrokeItem.fromJson(Map<String, dynamic> json) {
    final pts = (json['points'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CanvasPoint.fromJson)
        .toList();
    return CanvasStrokeItem(
      id: json['id']?.toString() ?? '',
      points: pts,
      colorHex: json['colorHex']?.toString() ?? '#1A6DC4',
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 2.5,
      isHighlighter: json['isHighlighter'] == true,
    );
  }

  final String id;
  final List<CanvasPoint> points;
  String colorHex;
  double strokeWidth;
  bool isHighlighter;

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
        if (isHighlighter) 'isHighlighter': isHighlighter,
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
    this.height = 128,
    this.colorHex = '#1A6DC4',
    this.shape = 'card',
    this.shapeType = CanvasShapeType.roundedRect,
    this.rotationRad = 0.0,
    this.fillColorHex = '',
    this.strokeColorHex = '',
    this.opacity = 1.0,
    this.cornerRadius = 10.0,
    this.strokeWidth = 1.6,
    this.locked = false,
    this.groupId = '',
    this.zIndex = 0,
    this.linkedPageId = '',
    this.linkedPageName = '',
    this.linkedDbViewId = '',
    this.linkedDbName = '',
    this.imagePath = '',
    this.mediaUrl = '',
    this.bookmarkDescription = '',
    this.codeLanguage = 'dart',
    this.htmlPreview = false,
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
      width: ((json['width'] as num?)?.toDouble() ?? 236.0).clamp(80.0, 1200.0),
      height:
          ((json['height'] as num?)?.toDouble() ?? 128.0).clamp(48.0, 1200.0),
      colorHex: json['colorHex']?.toString() ?? '#1A6DC4',
      shape: json['shape']?.toString() ?? 'card',
      shapeType: CanvasShapeType.fromKey(json['shapeType']?.toString()),
      rotationRad: (json['rotationRad'] as num?)?.toDouble() ?? 0.0,
      fillColorHex: json['fillColorHex']?.toString() ?? '',
      strokeColorHex: json['strokeColorHex']?.toString() ?? '',
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.1, 1.0),
      cornerRadius:
          ((json['cornerRadius'] as num?)?.toDouble() ?? 10.0).clamp(0.0, 48.0),
      strokeWidth:
          ((json['strokeWidth'] as num?)?.toDouble() ?? 1.6).clamp(0.5, 10.0),
      locked: json['locked'] == true,
      groupId: json['groupId']?.toString() ?? '',
      zIndex: (json['zIndex'] as num?)?.toInt() ?? 0,
      linkedPageId: linkedPageId,
      linkedPageName: json['linkedPageName']?.toString() ?? '',
      linkedDbViewId: json['linkedDbViewId']?.toString() ?? '',
      linkedDbName: json['linkedDbName']?.toString() ?? '',
      imagePath: json['imagePath']?.toString() ?? '',
      mediaUrl: json['mediaUrl']?.toString() ?? '',
      bookmarkDescription: json['bookmarkDescription']?.toString() ?? '',
      codeLanguage: json['codeLanguage']?.toString() ?? 'dart',
      htmlPreview: json['htmlPreview'] == true,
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
  CanvasShapeType shapeType;
  double rotationRad;
  String fillColorHex;
  String strokeColorHex;
  double opacity;
  double cornerRadius;
  double strokeWidth;
  bool locked;
  String groupId;
  int zIndex;
  String linkedPageId;
  String linkedPageName;
  String linkedDbViewId;
  String linkedDbName;
  String imagePath;
  String mediaUrl;
  String bookmarkDescription;
  String codeLanguage;
  bool htmlPreview;
  String equationTex;
  bool collapsed;

  CanvasNodeItem cloneWithId(String newId, {double offsetX = 24, double offsetY = 24}) {
    return CanvasNodeItem.fromJson({
      ...toJson(),
      'id': newId,
      'x': x + offsetX,
      'y': y + offsetY,
      'groupId': '',
    });
  }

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
        if (kind == CanvasCardKind.shape) 'shapeType': shapeType.key,
        if (rotationRad != 0.0) 'rotationRad': rotationRad,
        if (fillColorHex.isNotEmpty) 'fillColorHex': fillColorHex,
        if (strokeColorHex.isNotEmpty) 'strokeColorHex': strokeColorHex,
        if (opacity != 1.0) 'opacity': opacity,
        if (cornerRadius != 10.0) 'cornerRadius': cornerRadius,
        if (strokeWidth != 1.6) 'strokeWidth': strokeWidth,
        if (locked) 'locked': locked,
        if (groupId.isNotEmpty) 'groupId': groupId,
        if (zIndex != 0) 'zIndex': zIndex,
        if (linkedPageId.isNotEmpty) 'linkedPageId': linkedPageId,
        if (linkedPageName.isNotEmpty) 'linkedPageName': linkedPageName,
        if (linkedDbViewId.isNotEmpty) 'linkedDbViewId': linkedDbViewId,
        if (linkedDbName.isNotEmpty) 'linkedDbName': linkedDbName,
        if (imagePath.isNotEmpty) 'imagePath': imagePath,
        if (mediaUrl.isNotEmpty) 'mediaUrl': mediaUrl,
        if (bookmarkDescription.isNotEmpty)
          'bookmarkDescription': bookmarkDescription,
        if (kind == CanvasCardKind.code) 'codeLanguage': codeLanguage,
        if (htmlPreview) 'htmlPreview': htmlPreview,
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
    this.routing = CanvasEdgeRouting.curved,
    this.colorHex = '',
  });

  factory CanvasEdgeItem.fromJson(Map<String, dynamic> json) {
    return CanvasEdgeItem(
      id: json['id']?.toString() ?? '',
      fromId: json['fromId']?.toString() ?? '',
      toId: json['toId']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      arrowStyle: CanvasConnectorArrow.fromKey(json['arrowStyle']?.toString()),
      routing: CanvasEdgeRouting.fromKey(json['routing']?.toString()),
      colorHex: json['colorHex']?.toString() ?? '',
    );
  }

  final String id;
  final String fromId;
  final String toId;
  String label;
  CanvasConnectorArrow arrowStyle;
  CanvasEdgeRouting routing;
  String colorHex;

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromId': fromId,
        'toId': toId,
        if (label.isNotEmpty) 'label': label,
        'arrowStyle': arrowStyle.key,
        if (routing != CanvasEdgeRouting.curved) 'routing': routing.key,
        if (colorHex.isNotEmpty) 'colorHex': colorHex,
      };
}

class SnapAlignResult {
  const SnapAlignResult({
    required this.x,
    required this.y,
    this.verticalGuides = const [],
    this.horizontalGuides = const [],
  });

  final double x;
  final double y;
  final List<double> verticalGuides;
  final List<double> horizontalGuides;
}

/// Complete Infinite Whiteboard payload, backwards-compatible with legacy
/// v1/v2 `notely_mind_map` blocks (`{title, nodes, edges}`).
class InfiniteCanvasData {
  InfiniteCanvasData({
    this.version = 3,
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
      title: 'Whiteboard',
      nodes: [
        CanvasNodeItem(
          id: 'root',
          title: 'Central Topic',
          body:
              'Click anywhere on this card to edit in-place, type / for block shortcuts, or drag + handles.',
          x: -118,
          y: -60,
          shape: 'pill',
        ),
        CanvasNodeItem(
          id: 'b1',
          kind: CanvasCardKind.sticky,
          title: 'Quick Note',
          body: '• Drag resize handles\n• [ ] Add tasks inside cards\n• Group or lock shapes',
          x: 200,
          y: -170,
          colorHex: '#C28E0E',
        ),
        CanvasNodeItem(
          id: 'b2',
          kind: CanvasCardKind.shape,
          title: 'Flow Step',
          body: 'Shapes rotate & connect',
          x: 200,
          y: 20,
          width: 200,
          height: 104,
        ),
      ],
      edges: [
        CanvasEdgeItem(id: 'e1', fromId: 'root', toId: 'b1', label: 'note'),
        CanvasEdgeItem(
          id: 'e2',
          fromId: 'root',
          toId: 'b2',
          routing: CanvasEdgeRouting.elbow,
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
        version: math.max(rawVersion, 3),
        title: map['title']?.toString() ?? 'Whiteboard',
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

  /// Computes smart snap & alignment guides against sibling nodes (threshold 8px)
  /// and optional 16px grid snapping.
  SnapAlignResult computeSnapAndGuides(
    CanvasNodeItem moving, {
    double threshold = 8.0,
  }) {
    double x = moving.x;
    double y = moving.y;
    final vGuides = <double>[];
    final hGuides = <double>[];

    final xAnchors = [0.0, moving.width / 2, moving.width];
    final yAnchors = [0.0, moving.height / 2, moving.height];

    double bestDx = threshold + 1;
    double? bestSnapX;
    double? bestGuideX;

    double bestDy = threshold + 1;
    double? bestSnapY;
    double? bestGuideY;

    for (final other in nodes) {
      if (other.id == moving.id) continue;
      final otherXs = [other.x, other.x + other.width / 2, other.x + other.width];
      final otherYs = [other.y, other.y + other.height / 2, other.y + other.height];

      for (final a in xAnchors) {
        for (final tx in otherXs) {
          final dist = (x + a - tx).abs();
          if (dist <= threshold && dist < bestDx) {
            bestDx = dist;
            bestSnapX = tx - a;
            bestGuideX = tx;
          }
        }
      }
      for (final a in yAnchors) {
        for (final ty in otherYs) {
          final dist = (y + a - ty).abs();
          if (dist <= threshold && dist < bestDy) {
            bestDy = dist;
            bestSnapY = ty - a;
            bestGuideY = ty;
          }
        }
      }
    }

    if (bestSnapX != null && bestGuideX != null) {
      x = bestSnapX;
      vGuides.add(bestGuideX);
    } else if (snapToGrid) {
      x = (x / 16.0).round() * 16.0;
    }

    if (bestSnapY != null && bestGuideY != null) {
      y = bestSnapY;
      hGuides.add(bestGuideY);
    } else if (snapToGrid) {
      y = (y / 16.0).round() * 16.0;
    }

    return SnapAlignResult(
      x: x,
      y: y,
      verticalGuides: vGuides,
      horizontalGuides: hGuides,
    );
  }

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
