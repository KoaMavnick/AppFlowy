import 'package:appflowy/mobile/presentation/mobile_bottom_navigation_bar.dart';
import 'package:appflowy/mobile/presentation/setting/notifications_setting_group.dart';
import 'package:appflowy_ui/appflowy_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Item 12 - Mobile Bottom Nav Settings Replacement', () {
    test('last bottom nav item is Settings, replacing Notifications', () {
      expect(BottomNavigationBarItemType.values.length, 4);
      expect(
        BottomNavigationBarItemType.values.map((e) => e.name).toList(),
        ['home', 'search', 'add', 'settings'],
      );
      expect(
        BottomNavigationBarItemType.settings.routeName,
        mobileSettingsTabRoute,
      );
    });

    testWidgets(
        'NotificationsSettingGroup exposes Notifications & Reminders Inbox entry',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppFlowyTheme(
              data: AppFlowyDefaultTheme().light(),
              child: const SingleChildScrollView(
                child: NotificationsSettingGroup(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Notifications & Reminders Inbox'), findsOneWidget);
    });
  });
}
