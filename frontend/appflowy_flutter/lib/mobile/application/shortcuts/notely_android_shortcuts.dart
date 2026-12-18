import 'dart:async';
import 'dart:convert';

import 'package:appflowy/mobile/application/mobile_router.dart';
import 'package:appflowy/mobile/presentation/productivity/mobile_todos_page.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/startup/tasks/app_widget.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ShortcutUsageRecord {
  const ShortcutUsageRecord({
    required this.id,
    required this.label,
    required this.iconText,
    required this.deepLink,
    required this.count,
  });

  factory ShortcutUsageRecord.fromJson(Map<String, dynamic> json) =>
      ShortcutUsageRecord(
        id: json['id']?.toString() ?? '',
        label: json['label']?.toString() ?? 'Notely',
        iconText: json['iconText']?.toString() ?? '📝',
        deepLink: json['deepLink']?.toString() ?? 'notely://open/todos',
        count: (json['count'] as num?)?.toInt() ?? 1,
      );

  final String id;
  final String label;
  final String iconText;
  final String deepLink;
  final int count;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'iconText': iconText,
        'deepLink': deepLink,
        'count': count,
      };
}

/// Manages Android pinned home-screen shortcuts (`ShortcutManager.requestPinShortcut`),
/// usage-ranked dynamic launcher shortcuts, and cold/warm deep links that
/// respect Notely's App Lock gate.
class NotelyAndroidShortcutService {
  NotelyAndroidShortcutService._();

  static final NotelyAndroidShortcutService instance =
      NotelyAndroidShortcutService._();

  static const MethodChannel _channel =
      MethodChannel('io.notely.app/shortcuts');
  static const String _usagePrefsKey = 'notely_shortcut_usage_v1';

  Uri? _pendingUri;
  VoidCallback? _unlockListener;
  bool _initialized = false;

  @visibleForTesting
  Uri? get pendingUriForTest => _pendingUri;

  @visibleForTesting
  void resetForTest() {
    if (_unlockListener != null) {
      SecurityVaultService.instance.appLockedNotifier
          .removeListener(_unlockListener!);
      _unlockListener = null;
    }
    _pendingUri = null;
    _initialized = false;
  }

  static Uri buildViewDeepLink(String viewId) => Uri(
        scheme: 'notely',
        host: 'open',
        path: '/view',
        queryParameters: {'id': viewId},
      );

  static Uri buildTodosDeepLink() =>
      Uri(scheme: 'notely', host: 'open', path: '/todos');

  static Uri buildNewNoteDeepLink() =>
      Uri(scheme: 'notely', host: 'open', path: '/new-note');

  static Uri buildCounterDeepLink(String counterId, {String? viewId}) => Uri(
        scheme: 'notely',
        host: 'open',
        path: '/counter',
        queryParameters: {
          'id': counterId,
          if (viewId != null && viewId.isNotEmpty) 'viewId': viewId,
        },
      );

  /// Extracts a compact display glyph (emoji or first letter) from a ViewPB
  /// for rendering into an Android launcher shortcut bitmap.
  static String glyphForView(ViewPB view) {
    final extracted = NotelyViewIconHelper.extractIconAndTitle(
      view.name,
      existingIcon: view.icon.value,
      existingIconType: view.icon.ty,
    );
    if (extracted.icon.type == FlowyIconType.emoji &&
        extracted.icon.emoji.isNotEmpty) {
      return extracted.icon.emoji;
    }
    final cleanName = extracted.title.trim();
    if (cleanName.isNotEmpty) {
      return String.fromCharCode(cleanName.runes.first).toUpperCase();
    }
    return 'N';
  }

  void initialize() {
    if (_initialized) return;
    _initialized = true;
    if (!defaultTargetPlatform.name.toLowerCase().contains('android')) return;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink') {
        final raw = call.arguments?.toString();
        final uri = raw != null ? Uri.tryParse(raw) : null;
        if (uri != null) {
          await handleIncomingUri(uri);
        }
      }
    });

    unawaited(_checkInitialDeepLink());
  }

  Future<void> _checkInitialDeepLink() async {
    try {
      final raw = await _channel.invokeMethod<String>('getInitialDeepLink');
      if (raw != null && raw.isNotEmpty) {
        final uri = Uri.tryParse(raw);
        if (uri != null) {
          await handleIncomingUri(uri);
        }
      }
    } catch (_) {}
  }

  Future<bool> pinShortcut({
    required String id,
    required String label,
    required String iconGlyph,
    required Uri deepLinkUri,
  }) async {
    await recordUsageAndUpdateDynamicShortcuts(
      id: id,
      label: label,
      iconGlyph: iconGlyph,
      deepLinkUri: deepLinkUri,
    );
    if (!defaultTargetPlatform.name.toLowerCase().contains('android')) {
      return false;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('pinShortcut', {
        'id': id,
        'label': label.trim().isEmpty ? 'Notely' : label.trim(),
        'glyph': iconGlyph.isEmpty ? 'N' : iconGlyph,
        'deepLink': deepLinkUri.toString(),
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> pinViewShortcut(ViewPB view) {
    final clean = NotelyViewIconHelper.extractIconAndTitle(
      view.name,
      existingIcon: view.icon.value,
      existingIconType: view.icon.ty,
    ).title;
    return pinShortcut(
      id: 'view_${view.id}',
      label: clean.isEmpty ? 'Untitled' : clean,
      iconGlyph: glyphForView(view),
      deepLinkUri: buildViewDeepLink(view.id),
    );
  }

  Future<void> recordUsageAndUpdateDynamicShortcuts({
    required String id,
    required String label,
    required String iconGlyph,
    required Uri deepLinkUri,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_usagePrefsKey);
    final list = <ShortcutUsageRecord>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final item in (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()) {
          list.add(ShortcutUsageRecord.fromJson(item));
        }
      } catch (_) {}
    }

    final idx = list.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      final prev = list[idx];
      list[idx] = ShortcutUsageRecord(
        id: id,
        label: label,
        iconText: iconGlyph,
        deepLink: deepLinkUri.toString(),
        count: prev.count + 1,
      );
    } else {
      list.add(
        ShortcutUsageRecord(
          id: id,
          label: label,
          iconText: iconGlyph,
          deepLink: deepLinkUri.toString(),
          count: 1,
        ),
      );
    }
    list.sort((a, b) => b.count.compareTo(a.count));
    final trimmed = list.take(10).toList();
    await prefs.setString(
      _usagePrefsKey,
      jsonEncode(trimmed.map((e) => e.toJson()).toList()),
    );

    if (!defaultTargetPlatform.name.toLowerCase().contains('android')) return;
    try {
      final dynamicPayload = <Map<String, dynamic>>[
        {
          'id': 'todos_quick',
          'label': 'To-Dos',
          'glyph': '✓',
          'deepLink': buildTodosDeepLink().toString(),
        },
        {
          'id': 'new_note_quick',
          'label': 'New note',
          'glyph': '✎',
          'deepLink': buildNewNoteDeepLink().toString(),
        },
        ...trimmed.take(2).map(
              (r) => {
                'id': r.id,
                'label': r.label,
                'glyph': r.iconText,
                'deepLink': r.deepLink,
              },
            ),
      ];
      await _channel.invokeMethod<void>('updateDynamicShortcuts', {
        'shortcuts': dynamicPayload,
      });
    } catch (_) {}
  }

  /// Handles `notely://open/...` deep links. When App Lock is active, queues
  /// the deep link until unlock finishes so protected data stays hidden.
  Future<void> handleIncomingUri(
    Uri uri, {
    bool? isLockedOverride,
    Future<void> Function(Uri uri)? navigateOverride,
  }) async {
    if (uri.scheme != 'notely') return;

    final isLocked = isLockedOverride ??
        SecurityVaultService.instance.appLockedNotifier.value;
    if (isLocked) {
      _pendingUri = uri;
      _ensureUnlockObserver(navigateOverride: navigateOverride);
      return;
    }
    await _dispatchUri(uri, navigateOverride: navigateOverride);
  }

  void _ensureUnlockObserver({
    Future<void> Function(Uri uri)? navigateOverride,
  }) {
    if (_unlockListener != null) return;
    _unlockListener = () {
      if (!SecurityVaultService.instance.appLockedNotifier.value) {
        final pending = _pendingUri;
        _pendingUri = null;
        if (_unlockListener != null) {
          SecurityVaultService.instance.appLockedNotifier
              .removeListener(_unlockListener!);
          _unlockListener = null;
        }
        if (pending != null) {
          unawaited(_dispatchUri(pending, navigateOverride: navigateOverride));
        }
      }
    };
    SecurityVaultService.instance.appLockedNotifier
        .addListener(_unlockListener!);
  }

  Future<void> _dispatchUri(
    Uri uri, {
    Future<void> Function(Uri uri)? navigateOverride,
  }) async {
    if (navigateOverride != null) {
      await navigateOverride(uri);
      return;
    }
    final ctx = AppGlobals.rootNavKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      _pendingUri = uri;
      return;
    }

    final path = uri.path;
    if (path == '/todos') {
      await GoRouter.of(ctx).push(MobileTodosPage.routeName);
      return;
    }

    if (path == '/view') {
      final viewId = uri.queryParameters['id'] ?? '';
      if (viewId.isEmpty) return;
      final res = await ViewBackendService.getView(viewId);
      final view = res.fold((v) => v, (_) => null);
      if (view != null && ctx.mounted) {
        await ctx.pushView(view);
      }
      return;
    }

    if (path == '/counter') {
      final viewId = uri.queryParameters['viewId'] ?? '';
      if (viewId.isNotEmpty) {
        final res = await ViewBackendService.getView(viewId);
        final view = res.fold((v) => v, (_) => null);
        if (view != null && ctx.mounted) {
          await ctx.pushView(view);
        }
      }
      return;
    }

    if (path == '/new-note') {
      final views = await ViewBackendService.getAllViews()
          .then((r) => r.fold((s) => s.items, (_) => <ViewPB>[]));
      if (views.isEmpty) return;
      final parentId = views.first.parentViewId.isNotEmpty
          ? views.first.parentViewId
          : views.first.id;
      final created = await ViewBackendService.createView(
        parentViewId: parentId,
        name: 'Quick Note',
        layoutType: ViewLayoutPB.Document,
      );
      final newView = created.fold((v) => v, (_) => null);
      if (newView != null && ctx.mounted) {
        await ctx.pushView(newView);
      }
    }
  }
}
