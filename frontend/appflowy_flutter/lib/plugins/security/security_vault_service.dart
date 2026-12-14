import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/ai_byok/secure_key_store.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/security/notely_crypto.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pbenum.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppLockConfig {
  const AppLockConfig({
    this.enabled = false,
    this.autoLockMinutes = 5,
    this.biometricsEnabled = false,
  });

  factory AppLockConfig.fromJson(Map<String, dynamic> json) => AppLockConfig(
        enabled: json['enabled'] as bool? ?? false,
        autoLockMinutes: (json['autoLockMinutes'] as num?)?.toInt() ?? 5,
        biometricsEnabled: json['biometricsEnabled'] as bool? ?? false,
      );

  final bool enabled;
  final int autoLockMinutes;
  final bool biometricsEnabled;

  AppLockConfig copyWith({
    bool? enabled,
    int? autoLockMinutes,
    bool? biometricsEnabled,
  }) =>
      AppLockConfig(
        enabled: enabled ?? this.enabled,
        autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
        biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'autoLockMinutes': autoLockMinutes,
        'biometricsEnabled': biometricsEnabled,
      };
}

/// Manages optional workspace-wide App Lock (PIN/password + auto-lock timer +
/// Android biometrics hook) and per-page / per-wiki AES-256-GCM encryption at
/// rest, excluding locked pages from AI context, search previews, and exports.
class SecurityVaultService {
  SecurityVaultService._();

  static final SecurityVaultService instance = SecurityVaultService._();

  static const String _appLockConfigKey = 'notely_app_lock_cfg_v1';
  static const String _appLockVerifierSecretKey = 'notely_app_lock_verifier';
  static const String _encryptedViewsKey = 'notely_encrypted_view_ids_v1';

  final ValueNotifier<bool> appLockedNotifier = ValueNotifier(false);
  final ValueNotifier<Set<String>> encryptedViewsNotifier =
      ValueNotifier(const {});

  final Set<String> _unlockedInSession = {};
  Timer? _inactivityTimer;
  DateTime _lastActivity = DateTime.now();
  AppLockConfig _config = const AppLockConfig();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    NotelyActiveEditorRegistry.isPageLockedChecker = isViewLocked;

    final prefs = await SharedPreferences.getInstance();
    final rawCfg = prefs.getString(_appLockConfigKey);
    if (rawCfg != null && rawCfg.isNotEmpty) {
      try {
        _config = AppLockConfig.fromJson(
          jsonDecode(rawCfg) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    final rawEnc = prefs.getStringList(_encryptedViewsKey) ?? const [];
    encryptedViewsNotifier.value = rawEnc.toSet();

    if (_config.enabled) {
      appLockedNotifier.value = true;
    }
    _restartInactivityTimer();
  }

  AppLockConfig get config => _config;

  bool isViewEncrypted(String viewId) =>
      encryptedViewsNotifier.value.contains(viewId);

  bool isViewLocked(String viewId) =>
      isViewEncrypted(viewId) && !_unlockedInSession.contains(viewId);

  void recordActivity() {
    _lastActivity = DateTime.now();
    _restartInactivityTimer();
  }

  void _restartInactivityTimer() {
    _inactivityTimer?.cancel();
    if (!_config.enabled || _config.autoLockMinutes <= 0) return;
    _inactivityTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final elapsed = DateTime.now().difference(_lastActivity).inMinutes;
      if (elapsed >= _config.autoLockMinutes && !appLockedNotifier.value) {
        lockAppNow();
      }
    });
  }

  void lockAppNow() {
    _unlockedInSession.clear();
    appLockedNotifier.value = true;
  }

  Future<void> configureAppLock({
    required bool enabled,
    String? newPinOrPassword,
    int? autoLockMinutes,
    bool? biometricsEnabled,
  }) async {
    if (enabled && newPinOrPassword != null && newPinOrPassword.isNotEmpty) {
      final salt = NotelyCrypto.randomBytes(16);
      final hash = NotelyCrypto.pbkdf2Sha256(
        password: newPinOrPassword,
        salt: salt,
        iterations: 30000,
      );
      final verifier = jsonEncode({
        'salt': base64Encode(salt),
        'hash': base64Encode(hash),
        'iter': 30000,
      });
      await OsSecureKeyStore.instance.setSecret(
        _appLockVerifierSecretKey,
        verifier,
      );
    } else if (!enabled) {
      await OsSecureKeyStore.instance.deleteSecret(_appLockVerifierSecretKey);
      appLockedNotifier.value = false;
    }

    _config = _config.copyWith(
      enabled: enabled,
      autoLockMinutes: autoLockMinutes ?? _config.autoLockMinutes,
      biometricsEnabled: biometricsEnabled ?? _config.biometricsEnabled,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_appLockConfigKey, jsonEncode(_config.toJson()));
    _restartInactivityTimer();
  }

  Future<bool> unlockAppWithPassword(String password) async {
    final raw = await OsSecureKeyStore.instance.getSecret(
      _appLockVerifierSecretKey,
    );
    if (raw == null || raw.isEmpty) {
      appLockedNotifier.value = false;
      return true;
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final salt = Uint8List.fromList(base64Decode(map['salt'] as String));
      final expected = base64Decode(map['hash'] as String);
      final iter = (map['iter'] as num?)?.toInt() ?? 30000;
      final actual = NotelyCrypto.pbkdf2Sha256(
        password: password,
        salt: salt,
        iterations: iter,
      );
      if (NotelyCrypto.constantTimeEquals(actual, expected)) {
        appLockedNotifier.value = false;
        recordActivity();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<Directory> _vaultDir([Directory? dirOverride]) async {
    final base = dirOverride ?? await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/notely_vault');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Encrypts [documentJson] using AES-256-GCM at rest in `<vault>/<viewId>.enc`
  /// and optionally replaces the live document node tree with a redacted stub
  /// so search indexes never index cleartext.
  Future<void> encryptViewDocument({
    required String viewId,
    required String password,
    required Map<String, dynamic> documentJson,
    bool replaceLiveDocWithStub = true,
    Directory? dirOverride,
    int kdfIterations = 60000,
  }) async {
    final dir = await _vaultDir(dirOverride);
    final sealedEnvelope = NotelyCrypto.encryptTextWithPassword(
      plaintext: jsonEncode(documentJson),
      password: password,
      iterations: kdfIterations,
    );
    await File('${dir.path}/$viewId.enc').writeAsString(
      sealedEnvelope,
      flush: true,
    );

    _unlockedInSession.remove(viewId);
    final nextSet = {...encryptedViewsNotifier.value, viewId};
    encryptedViewsNotifier.value = nextSet;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_encryptedViewsKey, nextSet.toList());

    if (replaceLiveDocWithStub) {
      final stub = Document.blank()
        ..insert(
          [0],
          [
            paragraphNode(
              text:
                  '🔒 Encrypted page — locked at rest with AES-256-GCM. Use "..." -> "Unlock / Decrypt Page" to view.',
            ),
          ],
        );
      final bytes = DocumentDataPBFromTo.fromDocument(stub)?.writeToBuffer();
      await ViewBackendService.createOrphanView(
        viewId: viewId,
        layoutType: ViewLayoutPB.Document,
        name: 'Locked Note',
        desc: '',
        initialDataBytes: bytes,
      );
    }
  }

  /// Decrypts `<vault>/<viewId>.enc` using [password], marks [viewId] unlocked
  /// in the current session, and restores the decrypted document JSON.
  Future<Map<String, dynamic>> unlockAndDecryptView({
    required String viewId,
    required String password,
    bool restoreLiveDoc = true,
    Directory? dirOverride,
  }) async {
    final dir = await _vaultDir(dirOverride);
    final file = File('${dir.path}/$viewId.enc');
    if (!await file.exists()) {
      throw StateError('Encrypted vault blob missing for $viewId.');
    }
    final envelope = await file.readAsString();
    final plainText = NotelyCrypto.decryptTextWithPassword(
      envelopeJson: envelope,
      password: password,
    );
    final docMap = jsonDecode(plainText) as Map<String, dynamic>;
    _unlockedInSession.add(viewId);

    if (restoreLiveDoc) {
      final doc = Document.fromJson(docMap);
      final bytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
      if (bytes != null) {
        await DocumentService().openDocument(documentId: viewId);
        final editor = NotelyActiveEditorRegistry.get(viewId);
        if (editor != null) {
          final txn = editor.transaction;
          if (editor.document.root.children.isNotEmpty) {
            txn.deleteNodes(editor.document.root.children.toList());
          }
          txn.insertNodes([0], doc.root.children.toList());
          await editor.apply(txn);
        }
      }
    }

    return docMap;
  }
}
