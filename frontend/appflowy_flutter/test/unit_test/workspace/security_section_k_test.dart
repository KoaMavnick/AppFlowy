import 'dart:io';
import 'dart:typed_data';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/security/notely_crypto.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _bytesToHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('AES-256-GCM matches NIST SP 800-38D Test Case 14 vector & rejects tampering', () {
    // NIST SP 800-38D Test Case 14 (256-bit all-zero key, 96-bit zero IV, 128-bit zero plaintext)
    final key = Uint8List(32);
    final iv = Uint8List(12);
    final pt = Uint8List(16);

    final sealed = NotelyCrypto.aes256GcmEncrypt(
      key: key,
      iv: iv,
      plaintext: pt,
    );
    expect(
      _bytesToHex(sealed.sublist(0, 16)),
      'cea7403d4d606b6e074ec5d3baf39d18',
    );
    expect(
      _bytesToHex(sealed.sublist(16)),
      'd0d1c8a799996bf0265b98b5d48ab919',
    );

    final decrypted = NotelyCrypto.aes256GcmDecrypt(
      key: key,
      iv: iv,
      ciphertextWithTag: sealed,
    );
    expect(decrypted, pt);

    // Flip 1 bit in ciphertext and verify GCM auth fails
    final corrupted = Uint8List.fromList(sealed);
    corrupted[3] ^= 0x01;
    expect(
      () => NotelyCrypto.aes256GcmDecrypt(
        key: key,
        iv: iv,
        ciphertextWithTag: corrupted,
      ),
      throwsStateError,
    );

    // Also verify non-zero NIST Test Case 15 roundtrip
    final k15 = _hexToBytes(
      'feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308',
    );
    final iv15 = _hexToBytes('cafebabefacedbaddecaf888');
    final pt15 = _hexToBytes(
      'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
      '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255',
    );
    final sealed15 = NotelyCrypto.aes256GcmEncrypt(
      key: k15,
      iv: iv15,
      plaintext: pt15,
    );
    expect(
      _bytesToHex(sealed15.sublist(0, pt15.length)),
      '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
      '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad',
    );
    expect(
      _bytesToHex(sealed15.sublist(pt15.length)),
      'b094dac5d93471bdec1a502270e3cc6c',
    );
  });

  test('App Lock & per-page AES-256-GCM encryption protect locked notes', () async {
    final tmpVault = await Directory.systemTemp.createTemp('notely_vault_test');
    final svc = SecurityVaultService.instance;
    await svc.initialize();

    await svc.configureAppLock(
      enabled: true,
      newPinOrPassword: '4321',
      autoLockMinutes: 5,
    );
    svc.lockAppNow();
    expect(svc.appLockedNotifier.value, isTrue);
    expect(await svc.unlockAppWithPassword('0000'), isFalse);
    expect(await svc.unlockAppWithPassword('4321'), isTrue);
    expect(svc.appLockedNotifier.value, isFalse);

    const viewId = 'secret_wiki_page';
    final docJson = {
      'document': {
        'type': 'page',
        'children': [
          {
            'type': 'paragraph',
            'data': {
              'delta': [
                {'insert': 'Top secret manuscript notes'},
              ],
            },
          },
        ],
      },
    };

    await svc.encryptViewDocument(
      viewId: viewId,
      password: 'vault-password',
      documentJson: docJson,
      replaceLiveDocWithStub: false,
      dirOverride: tmpVault,
      kdfIterations: 2000,
    );

    expect(svc.isViewEncrypted(viewId), isTrue);
    expect(svc.isViewLocked(viewId), isTrue);
    expect(
      NotelyActiveEditorRegistry.isPageEncryptedAndLocked(viewId),
      isTrue,
    );

    await expectLater(
      svc.unlockAndDecryptView(
        viewId: viewId,
        password: 'wrong-password',
        restoreLiveDoc: false,
        dirOverride: tmpVault,
      ),
      throwsStateError,
    );

    final decrypted = await svc.unlockAndDecryptView(
      viewId: viewId,
      password: 'vault-password',
      restoreLiveDoc: false,
      dirOverride: tmpVault,
    );
    expect(svc.isViewLocked(viewId), isFalse);
    expect(
      ((decrypted['document'] as Map)['children'] as List).length,
      1,
    );

    // App lock clears per-page unlocked sessions immediately
    svc.lockAppNow();
    expect(svc.isViewLocked(viewId), isTrue);

    await tmpVault.delete(recursive: true);
  });

  test('Locking & unlocking preserves long/special-char titles, search privacy, and legacy fixtures', () async {
    final tmpVault = await Directory.systemTemp.createTemp('notely_vault_title_');
    try {
      final svc = SecurityVaultService.instance;
      await svc.initialize();

      const viewId = 'special_title_page';
      const longSpecialTitle =
          '🔐 Q4/2026 Architecture — "Alpha & Omega" [Confidential] #1 — 120% Plan (Draft)!';
      final originalDoc = {
        'document': {
          'type': 'page',
          'children': [
            {
              'type': 'paragraph',
              'data': {
                'delta': [
                  {'insert': 'Secret passphrase banana-xylophone inside body'},
                ],
              },
            },
          ],
        },
      };

      // Default hideTitle (false): title stays searchable & unhidden, content excluded
      await svc.encryptViewDocument(
        viewId: viewId,
        password: 'pw-1234',
        documentJson: originalDoc,
        replaceLiveDocWithStub: false,
        originalTitle: longSpecialTitle,
        dirOverride: tmpVault,
        kdfIterations: 2000,
      );

      expect(svc.isViewLocked(viewId), isTrue);
      expect(svc.isTitleHiddenSetting(viewId), isFalse);
      expect(svc.isTitleHiddenWhenLocked(viewId), isFalse);

      // Search allows matching visible title, denies body-only match, scrubs preview
      expect(
        svc.shouldIncludeInSearch(
          viewId: viewId,
          displayName: longSpecialTitle,
          query: 'Alpha & Omega',
        ),
        isTrue,
      );
      expect(
        svc.shouldIncludeInSearch(
          viewId: viewId,
          displayName: longSpecialTitle,
          query: 'banana-xylophone',
        ),
        isFalse,
      );
      expect(
        svc.sanitizedSearchPreview(
          viewId: viewId,
          rawContent: 'Secret passphrase banana-xylophone inside body',
        ),
        '',
      );

      // Unlocking restores clean document JSON with zero internal metadata keys
      final unlockedDoc = await svc.unlockAndDecryptView(
        viewId: viewId,
        password: 'pw-1234',
        restoreLiveDoc: false,
        dirOverride: tmpVault,
      );
      expect(unlockedDoc.containsKey('__notely_lock_meta'), isFalse);
      expect(
        (((unlockedDoc['document'] as Map)['children'] as List).first
                as Map)['data']['delta'][0]['insert'],
        'Secret passphrase banana-xylophone inside body',
      );
      expect(
        svc.sanitizedSearchPreview(
          viewId: viewId,
          rawContent: 'Secret passphrase banana-xylophone inside body',
        ),
        'Secret passphrase banana-xylophone inside body',
      );

      // Locking with hideTitle = true hides from title search as well
      const hiddenViewId = 'hidden_title_page';
      await svc.encryptViewDocument(
        viewId: hiddenViewId,
        password: 'pw-5678',
        documentJson: originalDoc,
        replaceLiveDocWithStub: false,
        hideTitle: true,
        originalTitle: 'Hidden Title Secret',
        dirOverride: tmpVault,
        kdfIterations: 2000,
      );
      expect(svc.isTitleHiddenWhenLocked(hiddenViewId), isTrue);
      expect(
        svc.shouldIncludeInSearch(
          viewId: hiddenViewId,
          displayName: 'Hidden Title Secret',
          query: 'Hidden Title',
        ),
        isFalse,
      );

      // Legacy `.enc` without __notely_lock_meta still decrypts losslessly
      final legacySealed = NotelyCrypto.encryptTextWithPassword(
        plaintext:
            '{"document":{"type":"page","children":[{"type":"paragraph","data":{"delta":[{"insert":"Legacy secret body"}]}}]}}',
        password: 'legacy-pw',
        iterations: 1500,
      );
      await File('${tmpVault.path}/notely_vault/legacy_note.enc')
          .writeAsString(legacySealed);
      final legacyDecrypted = await svc.unlockAndDecryptView(
        viewId: 'legacy_note',
        password: 'legacy-pw',
        restoreLiveDoc: false,
        dirOverride: tmpVault,
      );
      expect(
        (((legacyDecrypted['document'] as Map)['children'] as List).first
                as Map)['data']['delta'][0]['insert'],
        'Legacy secret body',
      );
    } finally {
      await tmpVault.delete(recursive: true);
    }
  });
}
