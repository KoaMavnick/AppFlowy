import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/document/presentation/editor_plugins/header/emoji_icon_widget.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/shared/icon_emoji_picker/icon_picker.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class ParsedIconTitle {
  const ParsedIconTitle({
    required this.title,
    required this.icon,
    required this.wasMerged,
  });

  final String title;
  final EmojiIconData icon;
  final bool wasMerged;
}

/// Centralized parser & sanitizer guaranteeing icon payloads (`{"groupName":...}`
/// JSON, emojis, custom images) NEVER leak as raw serialized text alongside
/// titles anywhere in Notely.
class NotelyViewIconHelper {
  const NotelyViewIconHelper._();

  static final RegExp _iconJsonRegex = RegExp(
    r'\{[^{}]*"groupName"\s*:[^{}]*"iconName"\s*:[^{}]*\}',
  );

  static bool isSerializedIconJson(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{') || !trimmed.endsWith('}')) return false;
    return trimmed.contains('"groupName"') && trimmed.contains('"iconName"');
  }

  /// Parses an icon value (either from [ViewIconPB] or a string attribute in
  /// cards/templates/projects) into a proper [EmojiIconData] so JSON icon specs
  /// render as SVG icons via [RawEmojiIconWidget] instead of raw JSON strings.
  static EmojiIconData parseRawIcon(
    String? raw, {
    ViewIconTypePB? protoType,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return EmojiIconData.none();

    if (protoType == ViewIconTypePB.Icon || isSerializedIconJson(trimmed)) {
      if (isValidIconJson(trimmed)) {
        return EmojiIconData(FlowyIconType.icon, trimmed);
      }
      return EmojiIconData.none();
    }

    if (protoType == ViewIconTypePB.Url ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('/') ||
        trimmed.contains('\\')) {
      return EmojiIconData(FlowyIconType.custom, trimmed);
    }

    // Also guard against unclosed / malformed `{"groupName"...` fragments
    if (trimmed.startsWith('{') && trimmed.contains('"groupName"')) {
      return EmojiIconData.none();
    }

    return EmojiIconData(FlowyIconType.emoji, trimmed);
  }

  static bool isValidIconJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      final group = decoded['groupName']?.toString() ?? '';
      final icon = decoded['iconName']?.toString() ?? '';
      return group.isNotEmpty && icon.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static EmojiIconData fromView(ViewPB view) {
    return parseRawIcon(view.icon.value, protoType: view.icon.ty);
  }

  /// Extracts a human-readable title and separates any accidentally merged
  /// `{"groupName":...,"iconName":...}` JSON payload into [ParsedIconTitle.icon].
  static ParsedIconTitle extractIconAndTitle(
    String? rawTitle, {
    String? existingIcon,
    ViewIconTypePB? existingIconType,
    String fallbackTitle = 'Untitled',
  }) {
    final baseTitle = (rawTitle ?? '').trim();
    var iconData = parseRawIcon(existingIcon, protoType: existingIconType);
    var wasMerged = false;

    final match = _iconJsonRegex.firstMatch(baseTitle);
    var cleaned = baseTitle;
    if (match != null) {
      final jsonPart = match.group(0)!;
      if (iconData.isEmpty) {
        final extracted = parseRawIcon(jsonPart, protoType: ViewIconTypePB.Icon);
        if (extracted.isNotEmpty) {
          iconData = extracted;
        }
      }
      cleaned = baseTitle.replaceAll(_iconJsonRegex, '').trim();
      cleaned = cleaned.replaceFirst(RegExp(r'^[\s\-:|/·]+'), '').trim();
      wasMerged = true;
    }

    return ParsedIconTitle(
      title: cleaned.isEmpty ? fallbackTitle : cleaned,
      icon: iconData,
      wasMerged: wasMerged,
    );
  }

  /// Returns a clean display title guaranteed free of `{"groupName":...}` JSON.
  static String sanitizeTitleOnly(
    String? rawTitle, {
    String fallback = 'Untitled',
  }) {
    return extractIconAndTitle(
      rawTitle,
      fallbackTitle: fallback,
    ).title;
  }

  /// Returns a short UI-friendly icon string for text controllers or legacy
  /// string-only contexts, hiding raw `{"groupName":...}` JSON behind an SVG
  /// preview elsewhere rather than exposing JSON text in an input box.
  static String editableIconString(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    if (isSerializedIconJson(trimmed)) return '';
    return trimmed;
  }
}

/// Renders a page/database/card/project icon cleanly (emoji, AppFlowy SVG icon
/// JSON, custom URL/image, or fallback vector icon) and NEVER prints raw JSON.
class NotelyViewIcon extends StatelessWidget {
  const NotelyViewIcon({
    super.key,
    this.view,
    this.iconData,
    this.rawIcon,
    this.size = 16,
    this.fallbackIcon,
    this.fallbackColor,
  });

  factory NotelyViewIcon.fromView(
    ViewPB view, {
    Key? key,
    double size = 16,
    IconData? fallbackIcon,
    Color? fallbackColor,
  }) {
    return NotelyViewIcon(
      key: key,
      view: view,
      iconData: NotelyViewIconHelper.fromView(view),
      size: size,
      fallbackIcon: fallbackIcon,
      fallbackColor: fallbackColor,
    );
  }

  factory NotelyViewIcon.fromRawIcon(
    String? rawIcon, {
    Key? key,
    double size = 16,
    IconData? fallbackIcon,
    Color? fallbackColor,
  }) {
    return NotelyViewIcon(
      key: key,
      rawIcon: rawIcon,
      iconData: NotelyViewIconHelper.parseRawIcon(rawIcon),
      size: size,
      fallbackIcon: fallbackIcon,
      fallbackColor: fallbackColor,
    );
  }

  final ViewPB? view;
  final EmojiIconData? iconData;
  final String? rawIcon;
  final double size;
  final IconData? fallbackIcon;
  final Color? fallbackColor;

  @override
  Widget build(BuildContext context) {
    final resolved = iconData ??
        (view != null
            ? NotelyViewIconHelper.fromView(view!)
            : NotelyViewIconHelper.parseRawIcon(rawIcon));

    if (resolved.isNotEmpty) {
      if (resolved.type == FlowyIconType.icon) {
        try {
          final parsed = IconsData.fromJson(
            jsonDecode(resolved.emoji) as Map<String, dynamic>,
          );
          final svg = parsed.svgString;
          if (svg == null || svg.isEmpty) {
            return _buildFallback(context);
          }
        } catch (_) {
          return _buildFallback(context);
        }
      }
      return SizedBox(
        width: size + 2,
        height: size + 2,
        child: Center(
          child: RawEmojiIconWidget(
            emoji: resolved,
            emojiSize: size,
            lineHeight: 1.15,
          ),
        ),
      );
    }

    return _buildFallback(context);
  }

  Widget _buildFallback(BuildContext context) {
    if (view != null && fallbackIcon == null) {
      return view!.defaultIcon(size: Size.square(size));
    }
    return Icon(
      fallbackIcon ?? Icons.description_outlined,
      size: size,
      color: fallbackColor ?? Theme.of(context).colorScheme.onSurfaceVariant,
    );
  }
}

/// Idempotent migration that backs up affected views/projects and splits any
/// merged `{"groupName":...}` JSON stored inside titles into separate icon and
/// clean title fields.
class NotelyIconTitleMigration {
  const NotelyIconTitleMigration._();

  static Future<int> runIfNeeded({
    Directory? backupDirOverride,
  }) async {
    int fixedCount = 0;
    final backupRecords = <Map<String, dynamic>>[];

    try {
      final allViews = await ViewBackendService.getAllViews()
          .fold<List<ViewPB>>((r) => r.items, (_) => const []);
      for (final view in allViews) {
        final parsed = NotelyViewIconHelper.extractIconAndTitle(
          view.name,
          existingIcon: view.icon.value,
          existingIconType: view.icon.ty,
        );
        if (parsed.wasMerged) {
          backupRecords.add({
            'kind': 'view',
            'id': view.id,
            'oldName': view.name,
            'oldIcon': view.icon.value,
            'newName': parsed.title,
          });
          await ViewBackendService.updateView(
            viewId: view.id,
            name: parsed.title,
          );
          if (view.icon.value.isEmpty && parsed.icon.isNotEmpty) {
            await ViewBackendService.updateViewIcon(
              view: view,
              viewIcon: parsed.icon,
            );
          }
          fixedCount++;
        }
      }
    } catch (_) {}

    try {
      final projects = await WritingProjectStore.instance.loadAll();
      for (final project in projects.values) {
        final parsedTitle = NotelyViewIconHelper.extractIconAndTitle(
          project.title,
          fallbackTitle: 'Untitled Project',
        );
        bool projectDirty = parsedTitle.wasMerged;
        var nextTitle = project.title;
        if (parsedTitle.wasMerged) {
          nextTitle = parsedTitle.title;
        }
        final nextDocs = project.documents.map((d) {
          final parsedDoc = NotelyViewIconHelper.extractIconAndTitle(
            d.name,
          );
          if (parsedDoc.wasMerged) {
            projectDirty = true;
            return d.copyWith(name: parsedDoc.title);
          }
          return d;
        }).toList();

        if (projectDirty) {
          backupRecords.add({
            'kind': 'writing_project',
            'id': project.id,
            'oldTitle': project.title,
            'newTitle': nextTitle,
          });
          await WritingProjectStore.instance.save(
            project.copyWith(
              title: nextTitle,
              documents: nextDocs,
            ),
          );
          fixedCount++;
        }
      }
    } catch (_) {}

    if (backupRecords.isNotEmpty) {
      await _writeBackup(backupRecords, dirOverride: backupDirOverride);
    }
    return fixedCount;
  }

  static Future<File> writeBackupForRecords(
    List<Map<String, dynamic>> records, {
    Directory? dirOverride,
  }) =>
      _writeBackup(records, dirOverride: dirOverride);

  static Future<File> _writeBackup(
    List<Map<String, dynamic>> records, {
    Directory? dirOverride,
  }) async {
    final base = dirOverride ?? await getApplicationSupportDirectory();
    final backupDir = Directory('${base.path}/notely_backups');
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
    final ts = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final file = File('${backupDir.path}/icon_title_migration_$ts.json');
    await file.writeAsString(
      jsonEncode({
        'migratedAt': DateTime.now().toIso8601String(),
        'count': records.length,
        'records': records,
      }),
      flush: true,
    );
    return file;
  }
}
