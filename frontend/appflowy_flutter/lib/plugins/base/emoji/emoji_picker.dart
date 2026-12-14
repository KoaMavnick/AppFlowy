import 'dart:convert';
import 'dart:math';

import 'package:appflowy/plugins/base/emoji/emoji_picker_header.dart';
import 'package:appflowy/shared/icon_emoji_picker/emoji_search_bar.dart';
import 'package:appflowy/shared/icon_emoji_picker/emoji_skin_tone.dart';
import 'package:appflowy/shared/icon_emoji_picker/recent_icons.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_emoji_mart/flutter_emoji_mart.dart';

// Global in-memory cache so subsequent opens render synchronously on frame 0.
EmojiData? kCachedEmojiData;
Future<EmojiData>? _inflightEmojiLoad;
const _kRecentEmojiCategoryId = 'Recent';

EmojiData _decodeEmojiDataInIsolate(String rawJson) {
  return EmojiData.fromJson(
    Map<String, dynamic>.from(jsonDecode(rawJson) as Map),
  );
}

/// Preloads [EmojiData] off the UI isolate and warms [RecentIcons] so opening
/// the emoji picker is instantaneous.
Future<EmojiData> preloadEmojiData() async {
  if (kCachedEmojiData != null) {
    if (!RecentIcons.isLoaded) {
      await RecentIcons.getEmojiIds();
    }
    return kCachedEmojiData!;
  }
  final existing = _inflightEmojiLoad;
  if (existing != null) return existing;

  final future = () async {
    final raw = await rootBundle
        .loadString('packages/flutter_emoji_mart/assets/emoji_data.json');
    final data = await compute(_decodeEmojiDataInIsolate, raw);
    kCachedEmojiData = data;
    await RecentIcons.getEmojiIds();
    return data;
  }();

  _inflightEmojiLoad = future;
  try {
    return await future;
  } finally {
    _inflightEmojiLoad = null;
  }
}

class EmojiPickerResult {
  EmojiPickerResult({
    required this.emojiId,
    required this.emoji,
    this.isRandom = false,
  });

  final String emojiId;
  final String emoji;
  final bool isRandom;
}

class FlowyEmojiPicker extends StatefulWidget {
  const FlowyEmojiPicker({
    super.key,
    required this.onEmojiSelected,
    this.emojiPerLine = 9,
    this.ensureFocus = false,
  });

  final ValueChanged<EmojiPickerResult> onEmojiSelected;
  final int emojiPerLine;
  final bool ensureFocus;

  @override
  State<FlowyEmojiPicker> createState() => _FlowyEmojiPickerState();
}

class _FlowyEmojiPickerState extends State<FlowyEmojiPicker> {
  late EmojiData emojiData;
  bool loaded = false;

  @override
  void initState() {
    super.initState();

    // Fast synchronous path when preloaded + recent cache already warm.
    final cached = kCachedEmojiData;
    if (cached != null && RecentIcons.isLoaded) {
      emojiData = _withRecentCategory(cached, RecentIcons.getEmojiIdsSync());
      loaded = true;
      return;
    }

    if (cached != null) {
      loadEmojis(cached);
    } else {
      preloadEmojiData().then((value) {
        if (mounted) loadEmojis(value);
      });
    }
  }

  EmojiData _withRecentCategory(EmojiData data, List<String> recentIds) {
    if (recentIds.isEmpty) return data;
    final categories = List.of(data.categories);
    categories.insert(
      0,
      Category(
        id: _kRecentEmojiCategoryId,
        emojiIds: recentIds.sublist(0, min(widget.emojiPerLine, recentIds.length)),
      ),
    );
    return EmojiData(categories: categories, emojis: data.emojis);
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return const Center(
        child: SizedBox.square(
          dimension: 24.0,
          child: CircularProgressIndicator(strokeWidth: 2.0),
        ),
      );
    }

    return EmojiPicker(
      emojiData: emojiData,
      configuration: EmojiPickerConfiguration(
        showTabs: false,
        perLine: widget.emojiPerLine,
        defaultSkinTone: lastSelectedEmojiSkinTone ?? EmojiSkinTone.none,
      ),
      onEmojiSelected: (id, emoji) {
        widget.onEmojiSelected.call(
          EmojiPickerResult(emojiId: id, emoji: emoji),
        );
        RecentIcons.putEmoji(id);
      },
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      headerBuilder: (_, category) => FlowyEmojiHeader(category: category),
      itemBuilder: (context, emojiId, emoji, callback) {
        final name = emojiData.emojis[emojiId]?.name ?? '';
        // Lightweight virtualized tile (avoids heavy FlowyButton/FlowyTooltip
        // overlay overhead per cell across 1,800+ emojis).
        return RepaintBoundary(
          child: Tooltip(
            message: name,
            waitDuration: const Duration(milliseconds: 500),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => callback(emojiId, emoji),
              child: SizedBox.square(
                dimension: 36.0,
                child: Center(
                  child: Text(
                    emoji,
                    style: const TextStyle(fontSize: 22.0, height: 1.1),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      searchBarBuilder: (context, keyword, skinTone) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: FlowyEmojiSearchBar(
            emojiData: emojiData,
            ensureFocus: widget.ensureFocus,
            onKeywordChanged: (value) {
              keyword.value = value;
            },
            onSkinToneChanged: (value) {
              skinTone.value = value;
            },
            onRandomEmojiSelected: (id, emoji) {
              widget.onEmojiSelected.call(
                EmojiPickerResult(emojiId: id, emoji: emoji, isRandom: true),
              );
              RecentIcons.putEmoji(id);
            },
          ),
        );
      },
    );
  }

  void loadEmojis(EmojiData data) {
    if (RecentIcons.isLoaded) {
      emojiData = _withRecentCategory(data, RecentIcons.getEmojiIdsSync());
      if (mounted) setState(() => loaded = true);
      return;
    }
    RecentIcons.getEmojiIds().then((v) {
      emojiData = _withRecentCategory(data, v);
      if (mounted) setState(() => loaded = true);
    });
  }
}
