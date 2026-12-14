import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SidebarSectionId {
  favorites('favorites', 'Favorites'),
  recent('recent', 'Recent'),
  projects('projects', 'Writing Projects'),
  wikis('wikis', 'Wikis'),
  pages('pages', 'Workspace Pages'),
  trash('trash', 'Trash');

  const SidebarSectionId(this.id, this.label);
  final String id;
  final String label;

  static SidebarSectionId? fromId(String raw) {
    for (final s in SidebarSectionId.values) {
      if (s.id == raw) return s;
    }
    return null;
  }
}

enum SidebarIconStyle {
  minimal('minimal', 'Minimal monochrome'),
  emoji('emoji', 'Emoji & page icons'),
  outline('outline', 'Outlined badges');

  const SidebarIconStyle(this.id, this.label);
  final String id;
  final String label;

  static SidebarIconStyle fromId(String? raw) {
    return SidebarIconStyle.values.firstWhere(
      (s) => s.id == raw,
      orElse: () => SidebarIconStyle.emoji,
    );
  }
}

class SidebarCustomizationConfig {
  const SidebarCustomizationConfig({
    this.order = const [
      SidebarSectionId.favorites,
      SidebarSectionId.recent,
      SidebarSectionId.projects,
      SidebarSectionId.wikis,
      SidebarSectionId.pages,
    ],
    this.visible = const {
      SidebarSectionId.favorites: true,
      SidebarSectionId.recent: true,
      SidebarSectionId.projects: true,
      SidebarSectionId.wikis: true,
      SidebarSectionId.pages: true,
      SidebarSectionId.trash: true,
    },
    this.iconStyle = SidebarIconStyle.emoji,
  });

  factory SidebarCustomizationConfig.fromJson(Map<String, dynamic> json) {
    final parsedOrder = <SidebarSectionId>[];
    for (final raw in json['order'] as List<dynamic>? ?? const []) {
      final id = SidebarSectionId.fromId(raw.toString());
      if (id != null &&
          id != SidebarSectionId.trash &&
          !parsedOrder.contains(id)) {
        parsedOrder.add(id);
      }
    }
    for (final fallback in const [
      SidebarSectionId.favorites,
      SidebarSectionId.recent,
      SidebarSectionId.projects,
      SidebarSectionId.wikis,
      SidebarSectionId.pages,
    ]) {
      if (!parsedOrder.contains(fallback)) {
        parsedOrder.add(fallback);
      }
    }

    final visMap = <SidebarSectionId, bool>{
      for (final id in SidebarSectionId.values) id: true,
    };
    final rawVis = json['visible'] as Map<String, dynamic>? ?? const {};
    for (final e in rawVis.entries) {
      final id = SidebarSectionId.fromId(e.key);
      if (id != null && e.value is bool) {
        visMap[id] = e.value as bool;
      }
    }

    return SidebarCustomizationConfig(
      order: parsedOrder,
      visible: visMap,
      iconStyle: SidebarIconStyle.fromId(json['iconStyle']?.toString()),
    );
  }

  final List<SidebarSectionId> order;
  final Map<SidebarSectionId, bool> visible;
  final SidebarIconStyle iconStyle;

  bool isVisible(SidebarSectionId id) => visible[id] ?? true;

  SidebarCustomizationConfig copyWith({
    List<SidebarSectionId>? order,
    Map<SidebarSectionId, bool>? visible,
    SidebarIconStyle? iconStyle,
  }) =>
      SidebarCustomizationConfig(
        order: order ?? this.order,
        visible: visible ?? this.visible,
        iconStyle: iconStyle ?? this.iconStyle,
      );

  Map<String, dynamic> toJson() => {
        'order': order.map((s) => s.id).toList(),
        'visible': {
          for (final e in visible.entries) e.key.id: e.value,
        },
        'iconStyle': iconStyle.id,
      };
}

class SidebarCustomizationService {
  SidebarCustomizationService._();

  static final SidebarCustomizationService instance =
      SidebarCustomizationService._();

  static const String _storageKey = 'notely_sidebar_custom_v1';

  final ValueNotifier<SidebarCustomizationConfig> notifier = ValueNotifier(
    const SidebarCustomizationConfig(),
  );

  bool _loaded = false;

  Future<SidebarCustomizationConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final cfg = SidebarCustomizationConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        notifier.value = cfg;
      } catch (_) {}
    }
    _loaded = true;
    return notifier.value;
  }

  Future<void> save(SidebarCustomizationConfig config) async {
    notifier.value = config;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(config.toJson()));
  }

  Future<void> ensureLoaded() async {
    if (!_loaded) await load();
  }

  Future<void> toggleVisibility(SidebarSectionId id, bool show) async {
    final cur = notifier.value;
    final nextVis = {...cur.visible, id: show};
    await save(cur.copyWith(visible: nextVis));
  }

  Future<void> moveOrder(int fromIndex, int toIndex) async {
    final cur = notifier.value;
    if (fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= cur.order.length ||
        toIndex >= cur.order.length) {
      return;
    }
    final next = [...cur.order];
    final item = next.removeAt(fromIndex);
    next.insert(toIndex, item);
    await save(cur.copyWith(order: next));
  }

  Future<void> setIconStyle(SidebarIconStyle style) async {
    await save(notifier.value.copyWith(iconStyle: style));
  }

  Future<void> resetDefaults() async {
    await save(const SidebarCustomizationConfig());
  }
}
