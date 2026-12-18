import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Item 9 - TabSessionCodec & Reorder', () {
    test('encodes and decodes open tab ids, active index, and split pane view',
        () {
      final raw = TabSessionCodec.encode(
        tabIds: ['v1', 'v2', 'v3'],
        currentIndex: 1,
        secondaryViewId: 'v-split',
      );
      final decoded = TabSessionCodec.decode(raw);
      expect(decoded, isNotNull);
      expect(decoded!.tabIds, ['v1', 'v2', 'v3']);
      expect(decoded.currentIndex, 1);
      expect(decoded.secondaryViewId, 'v-split');
    });

    test('reorder adjusts active index properly when dragging tabs forward & backward',
        () {
      final tabs = ['a', 'b', 'c', 'd'];
      var active = 1; // 'b'
      // Drag 'b' (index 1) to index 3
      active = TabSessionCodec.reorder(tabs, 1, 3, active);
      expect(tabs, ['a', 'c', 'd', 'b']);
      expect(active, 3);

      // Drag 'a' (index 0) to index 2 -> 'b' shifts left to index 2
      active = TabSessionCodec.reorder(tabs, 0, 2, active);
      expect(tabs, ['c', 'd', 'a', 'b']);
      expect(active, 3);
    });
  });
}
