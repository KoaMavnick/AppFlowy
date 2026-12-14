import 'package:appflowy/plugins/base/emoji/emoji_picker.dart';
import 'package:appflowy/shared/icon_emoji_picker/recent_icons.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Item 7 - preloadEmojiData caches built-in emojis & RecentIcons sync flag works',
      () async {
    RecentIcons.enable = false;
    final loaded = await preloadEmojiData();
    expect(loaded.categories, isNotEmpty);
    expect(loaded.emojis, isNotEmpty);
    expect(kCachedEmojiData, same(loaded));
    expect(RecentIcons.getEmojiIdsSync(), isEmpty);
  });
}
