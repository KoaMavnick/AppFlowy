import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 18 - Synced Encrypted Page Vault (Ciphertext Lock -> Sync -> Unlock)',
      () {
    late Directory devADir;
    late Directory devBDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
      SecurityVaultService.instance.resetForTest();
      devADir = await Directory.systemTemp.createTemp('notely_vault_devA_');
      devBDir = await Directory.systemTemp.createTemp('notely_vault_devB_');
    });

    tearDown(() async {
      NotelyCloudExtrasSync.instance.stop();
      if (await devADir.exists()) await devADir.delete(recursive: true);
      if (await devBDir.exists()) await devBDir.delete(recursive: true);
    });

    test('lock on Device A -> sync ciphertext -> unlock on Device B recovers identical doc',
        () async {
      const viewId = 'secret-note-42';
      const originalDoc = {
        'document': {
          'type': 'page',
          'children': [
            {
              'type': 'paragraph',
              'data': {
                'delta': [
                  {'insert': 'Top-secret novel ending & bank PIN 9999'},
                ],
              },
            },
          ],
        },
      };

      // Device A locks page without overwriting its sidebar title.
      await SecurityVaultService.instance.encryptViewDocument(
        viewId: viewId,
        password: 'correct-horse-battery',
        passwordHint: 'XKCD favorite phrase',
        originalTitle: 'Act III Twist',
        documentJson: originalDoc,
        replaceLiveDocWithStub: false,
        dirOverride: devADir,
        kdfIterations: 2000,
      );

      expect(SecurityVaultService.instance.isViewLocked(viewId), isTrue);
      expect(
        SecurityVaultService.instance.sanitizedSearchPreview(
          viewId: viewId,
          rawContent: 'Top-secret novel ending',
        ),
        isEmpty,
      );
      expect(
        SecurityVaultService.instance.shouldIncludeInSearch(
          viewId: viewId,
          displayName: 'Act III Twist',
          query: 'Act III',
        ),
        isTrue,
      );

      // Export ciphertext bundle (no plaintext secrets!).
      final synced = await SecurityVaultService.instance.exportSyncedVaultState(
        dirOverride: devADir,
      );
      final encoded = jsonEncode(synced);
      expect(encoded.contains('correct-horse-battery'), isFalse);
      expect(encoded.contains('Top-secret novel ending'), isFalse);
      expect(encoded.contains('XKCD favorite phrase'), isTrue);

      // Simulate Device B clean slate importing synced payload.
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
      SecurityVaultService.instance.resetForTest();
      expect(SecurityVaultService.instance.isViewLocked(viewId), isFalse);

      final changed = await SecurityVaultService.instance.importSyncedVaultState(
        jsonDecode(encoded) as Map<String, dynamic>,
        dirOverride: devBDir,
      );
      expect(changed, isTrue);
      expect(SecurityVaultService.instance.isViewLocked(viewId), isTrue);
      expect(
        SecurityVaultService.instance.getHint(viewId),
        'XKCD favorite phrase',
      );

      // Wrong password fails cleanly.
      await expectLater(
        () => SecurityVaultService.instance.unlockAndDecryptView(
          viewId: viewId,
          password: 'wrong-password',
          restoreLiveDoc: false,
          dirOverride: devBDir,
        ),
        throwsA(anything),
      );

      // Right password on Device B decrypts identical document.
      final decrypted =
          await SecurityVaultService.instance.unlockAndDecryptView(
        viewId: viewId,
        password: 'correct-horse-battery',
        restoreLiveDoc: false,
        dirOverride: devBDir,
      );
      expect(decrypted['document'], originalDoc['document']);
      expect(SecurityVaultService.instance.isViewLocked(viewId), isFalse);
    });
  });
}
