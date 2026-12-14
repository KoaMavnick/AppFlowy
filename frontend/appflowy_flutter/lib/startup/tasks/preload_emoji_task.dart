import 'dart:async';

import 'package:appflowy/plugins/base/emoji/emoji_picker.dart';
import 'package:appflowy/startup/startup.dart';

/// Warms emoji data off the main UI isolate slightly after app launch so the
/// emoji picker opens without an initial JSON decode delay.
class PreloadEmojiTask extends LaunchTask {
  const PreloadEmojiTask();

  @override
  Future<void> initialize(LaunchContext context) async {
    await super.initialize(context);
    if (context.env.isUnitTest) return;

    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 800), () async {
        try {
          await preloadEmojiData();
        } catch (_) {
          // Non-fatal: FlowyEmojiPicker still loads on demand if needed.
        }
      }),
    );
  }
}
