import 'package:appflowy/mobile/application/shortcuts/notely_android_shortcuts.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 15 - Android Shortcuts & Deep Links', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
      NotelyAndroidShortcutService.instance.resetForTest();
      SecurityVaultService.instance.appLockedNotifier.value = false;
    });

    test('builds deep link URIs and extracts clean shortcut glyphs', () {
      expect(
        NotelyAndroidShortcutService.buildViewDeepLink('v-42').toString(),
        'notely://open/view?id=v-42',
      );
      expect(
        NotelyAndroidShortcutService.buildTodosDeepLink().toString(),
        'notely://open/todos',
      );
      expect(
        NotelyAndroidShortcutService.buildNewNoteDeepLink().toString(),
        'notely://open/new-note',
      );

      final emojiView = ViewPB()
        ..id = 'v-1'
        ..name = 'Roadmap'
        ..icon = (ViewIconPB()..value = '🚀');
      expect(NotelyAndroidShortcutService.glyphForView(emojiView), '🚀');

      final serializedTitleView = ViewPB()
        ..id = 'v-2'
        ..name = '{"groupName":"weather","iconName":"sun"} Book Notes';
      expect(
        NotelyAndroidShortcutService.glyphForView(serializedTitleView),
        'B',
      );
    });

    test('queues deep link while app-locked and dispatches after unlock',
        () async {
      SecurityVaultService.instance.appLockedNotifier.value = true;
      final navigated = <Uri>[];
      final target = NotelyAndroidShortcutService.buildViewDeepLink('view-99');

      await NotelyAndroidShortcutService.instance.handleIncomingUri(
        target,
        navigateOverride: (uri) async {
          navigated.add(uri);
        },
      );

      expect(navigated, isEmpty);
      expect(
        NotelyAndroidShortcutService.instance.pendingUriForTest,
        target,
      );

      SecurityVaultService.instance.appLockedNotifier.value = false;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(navigated, [target]);
      expect(
        NotelyAndroidShortcutService.instance.pendingUriForTest,
        isNull,
      );
    });
  });
}
