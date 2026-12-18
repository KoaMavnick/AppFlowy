import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/plugins/security/shake_to_lock_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 11 - ShakeToLockService & ShakeDetector', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('ShakeDetector detects two peaks within window and enforces cooldown',
        () {
      final detector = ShakeDetector(sensitivity: 4.0);
      final t0 = DateTime(2026, 12, 18, 10);

      // Gentle motion ignored
      expect(detector.evaluateSample(1.1, t0), isFalse);
      // First strong peak primes detector
      expect(
        detector.evaluateSample(
          2.6,
          t0.add(const Duration(milliseconds: 100)),
        ),
        isFalse,
      );
      // Second strong peak inside 650ms window triggers lock
      expect(
        detector.evaluateSample(
          2.7,
          t0.add(const Duration(milliseconds: 300)),
        ),
        isTrue,
      );
      // Immediately after, cooldown prevents repeat triggers
      expect(
        detector.evaluateSample(
          3.0,
          t0.add(const Duration(milliseconds: 500)),
        ),
        isFalse,
      );
    });

    test('handleShakeTriggered falls back to background when App Lock is disabled',
        () async {
      await SecurityVaultService.instance.configureAppLock(enabled: false);
      bool backgroundCalled = false;
      await ShakeToLockService.instance.handleShakeTriggered(
        backgroundOverride: () async {
          backgroundCalled = true;
        },
      );
      expect(backgroundCalled, isTrue);
    });

    test('handleShakeTriggered locks AppLockGate when App Lock is enabled',
        () async {
      await SecurityVaultService.instance.configureAppLock(
        enabled: true,
        newPinOrPassword: '1234',
      );
      await SecurityVaultService.instance.unlockAppWithPassword('1234');
      expect(SecurityVaultService.instance.appLockedNotifier.value, isFalse);

      await ShakeToLockService.instance.handleShakeTriggered();
      expect(SecurityVaultService.instance.appLockedNotifier.value, isTrue);
    });
  });
}
