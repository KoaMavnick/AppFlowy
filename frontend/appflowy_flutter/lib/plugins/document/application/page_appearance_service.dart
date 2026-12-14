import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PageFontStyle {
  standard('default', 'Default'),
  serif('serif', 'Serif'),
  mono('mono', 'Mono');

  const PageFontStyle(this.storageKey, this.label);
  final String storageKey;
  final String label;

  static PageFontStyle fromStorage(String? value) {
    return PageFontStyle.values.firstWhere(
      (style) => style.storageKey == value,
      orElse: () => PageFontStyle.standard,
    );
  }
}

class PageAppearanceSettings {
  const PageAppearanceSettings({
    this.fullWidth = false,
    this.smallText = false,
    this.fontStyle = PageFontStyle.standard,
  });

  factory PageAppearanceSettings.fromJson(Map<String, dynamic> json) {
    return PageAppearanceSettings(
      fullWidth: json['fullWidth'] == true,
      smallText: json['smallText'] == true,
      fontStyle: PageFontStyle.fromStorage(json['fontStyle'] as String?),
    );
  }

  final bool fullWidth;
  final bool smallText;
  final PageFontStyle fontStyle;

  Map<String, dynamic> toJson() => {
        'fullWidth': fullWidth,
        'smallText': smallText,
        'fontStyle': fontStyle.storageKey,
      };

  PageAppearanceSettings copyWith({
    bool? fullWidth,
    bool? smallText,
    PageFontStyle? fontStyle,
  }) {
    return PageAppearanceSettings(
      fullWidth: fullWidth ?? this.fullWidth,
      smallText: smallText ?? this.smallText,
      fontStyle: fontStyle ?? this.fontStyle,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PageAppearanceSettings &&
            other.fullWidth == fullWidth &&
            other.smallText == smallText &&
            other.fontStyle == fontStyle);
  }

  @override
  int get hashCode => Object.hash(fullWidth, smallText, fontStyle);
}

/// Offline per-page appearance settings (Full width, Small text, Serif/Mono font)
/// persisted locally via SharedPreferences.
class PageAppearanceService {
  PageAppearanceService._();

  static final PageAppearanceService instance = PageAppearanceService._();

  static const String _keyPrefix = 'notely_page_appearance_';

  final Map<String, ValueNotifier<PageAppearanceSettings>> _notifiers = {};
  final Set<String> _loadedIds = {};

  ValueNotifier<PageAppearanceSettings> notifierFor(String viewId) {
    final notifier = _notifiers.putIfAbsent(
      viewId,
      () => ValueNotifier<PageAppearanceSettings>(const PageAppearanceSettings()),
    );
    if (!_loadedIds.contains(viewId)) {
      _loadedIds.add(viewId);
      load(viewId);
    }
    return notifier;
  }

  PageAppearanceSettings getSync(String viewId) => notifierFor(viewId).value;

  Future<PageAppearanceSettings> load(String viewId) async {
    _loadedIds.add(viewId);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyPrefix$viewId');
    if (raw == null || raw.isEmpty) {
      return getSync(viewId);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final settings = PageAppearanceSettings.fromJson(decoded);
        notifierFor(viewId).value = settings;
        return settings;
      }
    } catch (_) {}
    return getSync(viewId);
  }

  Future<void> update(
    String viewId,
    PageAppearanceSettings settings,
  ) async {
    notifierFor(viewId).value = settings;
    _loadedIds.add(viewId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$viewId', jsonEncode(settings.toJson()));
  }

  Future<void> setFullWidth(String viewId, bool fullWidth) async {
    await update(viewId, getSync(viewId).copyWith(fullWidth: fullWidth));
  }

  Future<void> setSmallText(String viewId, bool smallText) async {
    await update(viewId, getSync(viewId).copyWith(smallText: smallText));
  }

  Future<void> setFontStyle(String viewId, PageFontStyle fontStyle) async {
    await update(viewId, getSync(viewId).copyWith(fontStyle: fontStyle));
  }

  @visibleForTesting
  void clearMemoryCache() {
    _loadedIds.clear();
    for (final notifier in _notifiers.values) {
      notifier.value = const PageAppearanceSettings();
    }
  }
}
