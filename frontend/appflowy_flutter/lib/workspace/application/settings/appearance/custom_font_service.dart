import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomFontEntry {
  const CustomFontEntry({
    required this.family,
    required this.filePath,
    required this.fileName,
  });

  factory CustomFontEntry.fromJson(Map<String, dynamic> json) =>
      CustomFontEntry(
        family: json['family']?.toString() ?? 'CustomFont',
        filePath: json['filePath']?.toString() ?? '',
        fileName: json['fileName']?.toString() ?? '',
      );

  final String family;
  final String filePath;
  final String fileName;

  Map<String, dynamic> toJson() => {
        'family': family,
        'filePath': filePath,
        'fileName': fileName,
      };
}

/// Manages searchable system font enumeration (`fc-list` on Linux + curated
/// fallbacks), persistent local `.ttf`/`.otf`/`.woff2` custom font uploads
/// registered dynamically into Flutter's engine via [FontLoader], and per-page
/// font overrides.
class CustomFontService {
  CustomFontService._();

  static final CustomFontService instance = CustomFontService._();

  static const String _customFontsKey = 'notely_custom_fonts_v1';
  static const String _pageFontsPrefix = 'notely_page_font_v1_';

  static const List<String> fallbackSystemFamilies = [
    'Inter',
    'IBM Plex Sans',
    'Lora',
    'JetBrains Mono',
    'Georgia',
    'Roboto',
    'Noto Sans',
    'Ubuntu',
    'Cantarell',
    'DejaVu Sans',
    'Liberation Sans',
  ];

  final ValueNotifier<List<CustomFontEntry>> customFontsNotifier =
      ValueNotifier(const []);
  List<String>? _cachedSystemFonts;

  static bool isSupportedFontFile(String pathOrName) {
    final lower = pathOrName.toLowerCase();
    return lower.endsWith('.ttf') ||
        lower.endsWith('.otf') ||
        lower.endsWith('.woff2');
  }

  /// Parses raw stdout lines from `fc-list : family` into sorted unique font
  /// family names.
  static List<String> parseFcListFamilies(String stdoutText) {
    final set = <String>{};
    for (final line in stdoutText.split('\n')) {
      for (final part in line.split(',')) {
        final clean = part.trim().replaceAll('"', '');
        if (clean.isNotEmpty) set.add(clean);
      }
    }
    final list = set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  Future<List<String>> enumerateSystemFonts({bool refresh = false}) async {
    if (!refresh && _cachedSystemFonts != null) {
      return _cachedSystemFonts!;
    }
    final combined = <String>{...fallbackSystemFamilies};
    if (Platform.isLinux) {
      try {
        final result = await Process.run('fc-list', [':', 'family'])
            .timeout(const Duration(seconds: 5));
        if (result.exitCode == 0) {
          combined.addAll(parseFcListFamilies(result.stdout.toString()));
        }
      } catch (_) {}
    }
    final sorted = combined.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    _cachedSystemFonts = sorted;
    return sorted;
  }

  static List<String> filterFonts(List<String> allFonts, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return allFonts;
    return allFonts.where((f) => f.toLowerCase().contains(q)).toList();
  }

  Future<List<CustomFontEntry>> loadCustomFonts({bool loadEngine = true}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customFontsKey);
    final list = <CustomFontEntry>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final item in (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()) {
          final entry = CustomFontEntry.fromJson(item);
          if (entry.filePath.isNotEmpty && File(entry.filePath).existsSync()) {
            list.add(entry);
            if (loadEngine) {
              await registerFontFileInEngine(entry.family, entry.filePath);
            }
          }
        }
      } catch (_) {}
    }
    customFontsNotifier.value = list;
    return list;
  }

  Future<void> registerFontFileInEngine(String family, String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
    } catch (_) {}
  }

  Future<CustomFontEntry?> uploadCustomFontFile(
    String sourcePath, {
    String? familyOverride,
    Directory? storageDirOverride,
  }) async {
    if (!isSupportedFontFile(sourcePath)) return null;
    final srcFile = File(sourcePath);
    if (!await srcFile.exists()) return null;

    final fileName = srcFile.uri.pathSegments.isNotEmpty
        ? srcFile.uri.pathSegments.last
        : 'font.ttf';
    final dot = fileName.lastIndexOf('.');
    final derivedFamily =
        dot > 0 ? fileName.substring(0, dot).replaceAll('_', ' ') : fileName;
    final family = (familyOverride != null && familyOverride.trim().isNotEmpty)
        ? familyOverride.trim()
        : derivedFamily;

    final baseDir =
        storageDirOverride ?? await getApplicationSupportDirectory();
    final fontsDir = Directory('${baseDir.path}/notely_fonts');
    if (!await fontsDir.exists()) {
      await fontsDir.create(recursive: true);
    }
    final destPath = '${fontsDir.path}/$fileName';
    await srcFile.copy(destPath);
    await registerFontFileInEngine(family, destPath);

    final current = await loadCustomFonts(loadEngine: false);
    final next = [
      ...current.where((e) => e.family != family),
      CustomFontEntry(
        family: family,
        filePath: destPath,
        fileName: fileName,
      ),
    ];
    await _persistCustomFonts(next);
    return next.last;
  }

  Future<void> removeCustomFont(String family) async {
    final current = await loadCustomFonts(loadEngine: false);
    final next = current.where((e) => e.family != family).toList();
    await _persistCustomFonts(next);
  }

  Future<void> _persistCustomFonts(List<CustomFontEntry> entries) async {
    customFontsNotifier.value = entries;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _customFontsKey,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> setPageFont(String viewId, String? fontFamily) async {
    final prefs = await SharedPreferences.getInstance();
    if (fontFamily == null || fontFamily.trim().isEmpty) {
      await prefs.remove('$_pageFontsPrefix$viewId');
    } else {
      await prefs.setString('$_pageFontsPrefix$viewId', fontFamily.trim());
    }
  }

  Future<String?> getPageFont(String viewId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_pageFontsPrefix$viewId');
  }
}
