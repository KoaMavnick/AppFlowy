import 'package:appflowy/plugins/blank/blank.dart';
import 'package:appflowy/workspace/presentation/home/home_stack.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Item 8 - PageNavigationHistory', () {
    test('records views, steps back/forward, and truncates forward stack on branch',
        () {
      final h = PageNavigationHistory();
      expect(h.canGoBack, isFalse);
      expect(h.canGoForward, isFalse);

      h.push('v1');
      h.push('v1'); // ignores adjacent duplicate
      expect(h.currentId, 'v1');
      expect(h.canGoBack, isFalse);

      h.push('v2');
      h.push('v3');
      expect(h.currentId, 'v3');
      expect(h.canGoBack, isTrue);
      expect(h.canGoForward, isFalse);

      expect(h.stepBack(), 'v2');
      expect(h.canGoBack, isTrue);
      expect(h.canGoForward, isTrue);

      expect(h.stepBack(), 'v1');
      expect(h.canGoBack, isFalse);
      expect(h.canGoForward, isTrue);

      expect(h.stepForward(), 'v2');
      expect(h.currentId, 'v2');

      // Branching pushes v4 and drops v3
      h.push('v4');
      expect(h.currentId, 'v4');
      expect(h.canGoForward, isFalse);
      expect(h.stepBack(), 'v2');
      expect(h.stepForward(), 'v4');
    });

    test('primary and secondary PageNotifiers keep independent histories', () {
      final primary = PageNotifier(plugin: BlankPagePlugin());
      final secondary = PageNotifier(plugin: BlankPagePlugin());
      primary.history.push('main-1');
      primary.history.push('main-2');
      secondary.history.push('split-a');
      secondary.history.push('split-b');

      expect(primary.history.stepBack(), 'main-1');
      expect(secondary.history.currentId, 'split-b');
      expect(secondary.history.stepBack(), 'split-a');
      primary.dispose();
      secondary.dispose();
    });
  });
}
