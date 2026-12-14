import 'package:appflowy/workspace/presentation/home/menu/sidebar/shared/sidebar_selection_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Item 1 - Sidebar multi-select & nested page handling', () {
    setUp(() {
      SidebarSelectionService.instance.resetForTest();
    });

    test('toggleId and selectRange select contiguous visible slices', () {
      final svc = SidebarSelectionService.instance;
      const visible = ['wiki', 'doc_1', 'doc_2', 'notes', 'script'];

      svc.toggleId('doc_1');
      expect(svc.selectedIds, {'doc_1'});
      expect(svc.isSelectionMode, isTrue);

      svc.selectRange('notes', visibleOrderOverride: visible);
      expect(svc.selectedIds, {'doc_1', 'doc_2', 'notes'});

      // Ctrl-toggle deselects one item inside range
      svc.toggleId('doc_2');
      expect(svc.selectedIds, {'doc_1', 'notes'});

      svc.exitSelectionMode();
      expect(svc.selectedIds, isEmpty);
      expect(svc.isSelectionMode, isFalse);
    });

    test('deduplicateTopLevelRoots drops descendants when ancestor is selected',
        () {
      final parentById = {
        'sub_a': 'wiki',
        'sub_a_child': 'sub_a',
        'sub_b': 'wiki',
        'standalone': 'space_1',
      };

      final roots = SidebarSelectionService.deduplicateTopLevelRoots(
        ['wiki', 'sub_a', 'sub_a_child', 'sub_b', 'standalone'],
        parentById,
      );

      expect(roots, ['wiki', 'standalone']);
    });

    test('isAncestorOf blocks moving parent folder into nested child', () {
      final parentById = {
        'child': 'parent',
        'grandchild': 'child',
      };

      expect(
        SidebarSelectionService.isAncestorOf('parent', 'grandchild', parentById),
        isTrue,
      );
      expect(
        SidebarSelectionService.isAncestorOf('grandchild', 'parent', parentById),
        isFalse,
      );
    });
  });
}
