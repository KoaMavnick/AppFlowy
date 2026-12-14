import 'dart:convert';

import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:collection/collection.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum StartupPageMode {
  lastOpened('last_opened', 'Last opened page'),
  firstPage('first_page', 'First workspace page'),
  specificPage('specific_page', 'Specific page');

  const StartupPageMode(this.storageKey, this.label);
  final String storageKey;
  final String label;

  static StartupPageMode fromStorage(String? value) {
    for (final mode in StartupPageMode.values) {
      if (mode.storageKey == value) return mode;
    }
    return StartupPageMode.lastOpened;
  }
}

class StartupPageSettings {
  const StartupPageSettings({
    this.mode = StartupPageMode.lastOpened,
    this.specificViewId = '',
    this.specificViewName = '',
  });

  factory StartupPageSettings.fromJson(Map<String, dynamic> json) {
    return StartupPageSettings(
      mode: StartupPageMode.fromStorage(json['mode'] as String?),
      specificViewId: json['specificViewId'] as String? ?? '',
      specificViewName: json['specificViewName'] as String? ?? '',
    );
  }

  final StartupPageMode mode;
  final String specificViewId;
  final String specificViewName;

  Map<String, dynamic> toJson() => {
        'mode': mode.storageKey,
        'specificViewId': specificViewId,
        'specificViewName': specificViewName,
      };

  StartupPageSettings copyWith({
    StartupPageMode? mode,
    String? specificViewId,
    String? specificViewName,
  }) {
    return StartupPageSettings(
      mode: mode ?? this.mode,
      specificViewId: specificViewId ?? this.specificViewId,
      specificViewName: specificViewName ?? this.specificViewName,
    );
  }
}

/// Persists and resolves the user's preferred initial page on Notely startup.
class StartupPagePreferenceService {
  StartupPagePreferenceService._();

  static final StartupPagePreferenceService instance =
      StartupPagePreferenceService._();

  static const String _prefsKey = 'notely_startup_page_settings_v1';

  Future<StartupPageSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return const StartupPageSettings();
    try {
      return StartupPageSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const StartupPageSettings();
    }
  }

  Future<void> save(StartupPageSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(settings.toJson()));
  }

  /// Resolves the view to open on startup given [settings], workspace [views],
  /// and the backend's [fallbackLatestView].
  ViewPB? resolveStartupView({
    required StartupPageSettings settings,
    required List<ViewPB> views,
    required ViewPB? fallbackLatestView,
  }) {
    switch (settings.mode) {
      case StartupPageMode.lastOpened:
        return fallbackLatestView;
      case StartupPageMode.specificPage:
        if (settings.specificViewId.isNotEmpty) {
          final target =
              views.firstWhereOrNull((v) => v.id == settings.specificViewId);
          if (target != null) return target;
        }
        return fallbackLatestView;
      case StartupPageMode.firstPage:
        final top = views.firstWhereOrNull(
          (v) => v.name.trim().isNotEmpty && !v.isSpace,
        );
        return top ?? fallbackLatestView;
    }
  }

  Future<ViewPB?> resolveFromWorkspace(ViewPB? fallbackLatestView) async {
    final settings = await load();
    if (settings.mode == StartupPageMode.lastOpened) {
      return fallbackLatestView;
    }
    final views = await ViewBackendService.getAllViews().then(
      (res) => res.fold((r) => r.items, (_) => <ViewPB>[]),
    );
    return resolveStartupView(
      settings: settings,
      views: views,
      fallbackLatestView: fallbackLatestView,
    );
  }
}
