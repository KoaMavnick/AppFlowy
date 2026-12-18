import 'package:appflowy/workspace/presentation/home/menu/sidebar/shared/sidebar_new_page_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Item 10 - SearchableNewPageMenu', () {
    testWidgets('filters live by query and supports ArrowDown + Enter selection',
        (tester) async {
      String? chosen;
      final entries = [
        const NewPageMenuEntry(
          value: '__new_novel__',
          label: 'New Novel Project...',
          section: 'Projects',
          emoji: '📚',
        ),
        const NewPageMenuEntry(
          value: 'kind:whiteboard',
          label: 'Whiteboard',
          section: 'Page Formats',
          iconData: Icons.draw_outlined,
        ),
        const NewPageMenuEntry(
          value: 'bundle:finance',
          label: 'Finance Tracker',
          section: 'Templates',
          emoji: '💰',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchableNewPageMenu(
              entries: entries,
              onSelected: (v) => chosen = v,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'tr');
      await tester.pump();
      expect(find.text('Finance Tracker'), findsOneWidget);
      expect(find.text('Whiteboard'), findsNothing);

      // Clear query and test keyboard Down + Enter selects 2nd entry ('kind:whiteboard')
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(chosen, 'kind:whiteboard');
    });
  });
}
