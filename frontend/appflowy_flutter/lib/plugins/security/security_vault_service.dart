import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/ai_byok/secure_key_store.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/document/application/editor_transaction_adapter.dart';
import 'package:appflowy/plugins/security/notely_crypto.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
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
  static const String _hiddenTitleViewsKey = 'notely_hidden_title_view_ids_v1';
  static const String _vaultSyncMetaKey = 'notely_vault_sync_meta_v1';
  static const String _lockMetaKey = '__notely_lock_meta';

  final ValueNotifier<bool> appLockedNotifier = ValueNotifier(false);
  final ValueNotifier<Set<String>> encryptedViewsNotifier =
      ValueNotifier(const {});
  final ValueNotifier<Set<String>> unlockedInSessionNotifier =
      ValueNotifier(const {});
  final ValueNotifier<Set<String>> hiddenTitleViewsNotifier =
      ValueNotifier(const {});
  final ValueNotifier<Set<String>> legacyRenameNeededNotifier =
      ValueNotifier(const {});
  final ValueNotifier<Map<String, String>> hintsNotifier =
      ValueNotifier(const {});

  final Set<String> _unlockedInSession = {};
  final Map<String, int> _viewUpdatedAtMs = {};
  Timer? _inactivityTimer;
  DateTime _lastActivity = DateTime.now();
  AppLockConfig _config = const AppLockConfig();
  bool _initialized = false;

  @visibleForTesting
  void resetForTest() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    _unlockedInSession.clear();
    _viewUpdatedAtMs.clear();
    encryptedViewsNotifier.value = const {};
    unlockedInSessionNotifier.value = const {};
    hiddenTitleViewsNotifier.value = const {};
    legacyRenameNeededNotifier.value = const {};
    hintsNotifier.value = const {};
    appLockedNotifier.value = false;
    _initialized = false;
  }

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
    final rawHidden = prefs.getStringList(_hiddenTitleViewsKey) ?? const [];
    hiddenTitleViewsNotifier.value = rawHidden.toSet();

    final rawMeta = prefs.getString(_vaultSyncMetaKey);
    if (rawMeta != null && rawMeta.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMeta) as Map<String, dynamic>;
        final loadedHints = <String, String>{};
        decoded.forEach((vid, v) {
          if (v is Map<String, dynamic>) {
            final h = (v['hint'] ?? '').toString().trim();
            if (h.isNotEmpty) loadedHints[vid] = h;
            final ts = (v['updatedAtMs'] as num?)?.toInt();
            if (ts != null) _viewUpdatedAtMs[vid] = ts;
          }
        });
        hintsNotifier.value = loadedHints;
      } catch (_) {}
    }

    if (_config.enabled) {
      appLockedNotifier.value = true;
    }
    _restartInactivityTimer();
  }

  Future<void> reloadFromPrefs() async {
    _initialized = false;
    await initialize();
  }

  AppLockConfig get config => _config;

  bool isViewEncrypted(String viewId) =>
      encryptedViewsNotifier.value.contains(viewId);

  bool isViewLocked(String viewId) =>
      isViewEncrypted(viewId) && !_unlockedInSession.contains(viewId);

  String getHint(String viewId) => hintsNotifier.value[viewId] ?? '';

  bool isTitleHiddenSetting(String viewId) =>
      hiddenTitleViewsNotifier.value.contains(viewId);

  bool isTitleHiddenWhenLocked(String viewId) =>
      isViewLocked(viewId) && isTitleHiddenSetting(viewId);

  bool shouldIncludeInSearch({
    required String viewId,
    required String displayName,
    required String query,
  }) {
    if (!isViewLocked(viewId)) return true;
    if (isTitleHiddenWhenLocked(viewId)) return false;
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return false;
    return displayName.toLowerCase().contains(trimmed);
  }

  String sanitizedSearchPreview({
    required String viewId,
    required String rawContent,
  }) {
    if (isViewLocked(viewId)) return '';
    return rawContent;
  }

  void clearLegacyRenameFlag(String viewId) {
    if (!legacyRenameNeededNotifier.value.contains(viewId)) return;
    final next = Set<String>.from(legacyRenameNeededNotifier.value)
      ..remove(viewId);
    legacyRenameNeededNotifier.value = next;
  }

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
    unlockedInSessionNotifier.value = const {};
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

  /// Resolves the sealed envelope `.enc` file for [viewId] using the same
  /// `notely_vault/` root directory used by encryption/decryption and sync.
  Future<File> vaultEnvelopeFile(
    String viewId, {
    Directory? dirOverride,
  }) async {
    final dir = await _vaultDir(dirOverride);
    return File('${dir.path}/$viewId.enc');
  }

  /// Encrypts [documentJson] using AES-256-GCM at rest in `<vault>/<viewId>.enc`
  /// and optionally replaces the live document node tree with a redacted stub
  /// so search indexes never index cleartext. Ciphertext envelopes sync via
  /// [NotelyCloudExtrasSync] while passwords and keys stay local.
  Future<void> encryptViewDocument({
    required String viewId,
    required String password,
    required Map<String, dynamic> documentJson,
    bool replaceLiveDocWithStub = true,
    bool hideTitle = false,
    String? passwordHint,
    String? originalTitle,
    ViewPB? view,
    Directory? dirOverride,
    int kdfIterations = 60000,
  }) async {
    final dir = await _vaultDir(dirOverride);
    final payloadToSeal = Map<String, dynamic>.from(documentJson);
    final resolvedTitle = originalTitle ?? view?.name;
    if (resolvedTitle != null || hideTitle) {
      payloadToSeal[_lockMetaKey] = {
        if (resolvedTitle != null) 'originalTitle': resolvedTitle,
        'hideTitle': hideTitle,
      };
    }

    final sealedEnvelope = NotelyCrypto.encryptTextWithPassword(
      plaintext: jsonEncode(payloadToSeal),
      password: password,
      iterations: kdfIterations,
    );
    await File('${dir.path}/$viewId.enc').writeAsString(
      sealedEnvelope,
      flush: true,
    );

    _unlockedInSession.remove(viewId);
    unlockedInSessionNotifier.value = Set<String>.from(_unlockedInSession);

    final nextHidden = Set<String>.from(hiddenTitleViewsNotifier.value);
    if (hideTitle) {
      nextHidden.add(viewId);
    } else {
      nextHidden.remove(viewId);
    }
    hiddenTitleViewsNotifier.value = nextHidden;

    final nextHints = Map<String, String>.from(hintsNotifier.value);
    final cleanHint = passwordHint?.trim() ?? '';
    if (cleanHint.isNotEmpty) {
      nextHints[viewId] = cleanHint;
    } else {
      nextHints.remove(viewId);
    }
    hintsNotifier.value = nextHints;
    _viewUpdatedAtMs[viewId] = DateTime.now().millisecondsSinceEpoch;

    final nextSet = {...encryptedViewsNotifier.value, viewId};
    encryptedViewsNotifier.value = nextSet;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_encryptedViewsKey, nextSet.toList());
    await prefs.setStringList(_hiddenTitleViewsKey, nextHidden.toList());
    await _persistSyncMeta(prefs);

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
      await _replaceDocumentContentInPlace(viewId: viewId, targetDoc: stub);
      if (hideTitle) {
        await ViewBackendService.updateView(
          viewId: viewId,
          name: 'Locked Note',
        );
      }
    }

    NotelyCloudExtrasSync.instance.notifyLocalChange();
  }

  Future<void> _persistSyncMeta(SharedPreferences prefs) async {
    final map = <String, dynamic>{};
    for (final vid in encryptedViewsNotifier.value) {
      map[vid] = {
        'hideTitle': isTitleHiddenSetting(vid),
        if ((hintsNotifier.value[vid] ?? '').isNotEmpty)
          'hint': hintsNotifier.value[vid],
        'updatedAtMs':
            _viewUpdatedAtMs[vid] ?? DateTime.now().millisecondsSinceEpoch,
      };
    }
    await prefs.setString(_vaultSyncMetaKey, jsonEncode(map));
  }

  /// Exports sealed `.enc` ciphertext envelopes + non-secret lock metadata
  /// (`hideTitle`, optional hint, timestamp) so protected pages sync across
  /// devices without ever exposing passwords or plaintext content.
  Future<Map<String, dynamic>> exportSyncedVaultState({
    Directory? dirOverride,
  }) async {
    final dir = await _vaultDir(dirOverride);
    final viewsMap = <String, dynamic>{};
    for (final vid in encryptedViewsNotifier.value) {
      final encFile = File('${dir.path}/$vid.enc');
      if (!await encFile.exists()) continue;
      final envelope = await encFile.readAsString();
      final ts = _viewUpdatedAtMs[vid] ??
          (await encFile.lastModified()).millisecondsSinceEpoch;
      viewsMap[vid] = {
        'envelope': envelope,
        'hideTitle': isTitleHiddenSetting(vid),
        if ((hintsNotifier.value[vid] ?? '').isNotEmpty)
          'hint': hintsNotifier.value[vid],
        'updatedAtMs': ts,
        'locked': true,
      };
    }
    return {'views': viewsMap};
  }

  /// Merges synced ciphertext vault envelopes from another device idempotently,
  /// backing up any superseded local `.enc` envelope before overwriting.
  Future<bool> importSyncedVaultState(
    Map<String, dynamic> remoteVault, {
    Directory? dirOverride,
  }) async {
    final rawViews = remoteVault['views'];
    if (rawViews is! Map<String, dynamic> || rawViews.isEmpty) return false;

    final dir = await _vaultDir(dirOverride);
    final prefs = await SharedPreferences.getInstance();
    var changed = false;

    final nextEncrypted = Set<String>.from(encryptedViewsNotifier.value);
    final nextHidden = Set<String>.from(hiddenTitleViewsNotifier.value);
    final nextHints = Map<String, String>.from(hintsNotifier.value);

    for (final entry in rawViews.entries) {
      final vid = entry.key;
      final data = entry.value;
      if (vid.isEmpty || data is! Map<String, dynamic>) continue;
      final envelope = (data['envelope'] ?? '').toString();
      if (envelope.isEmpty) continue;
      final remoteTs = (data['updatedAtMs'] as num?)?.toInt() ?? 0;
      final localTs = _viewUpdatedAtMs[vid] ?? 0;
      final localFile = File('${dir.path}/$vid.enc');
      final hasLocal = await localFile.exists();

      if (hasLocal && remoteTs <= localTs) continue;

      if (hasLocal) {
        final backupDir = Directory('${dir.path}/backups');
        if (!await backupDir.exists()) {
          await backupDir.create(recursive: true);
        }
        final bakName =
            '${vid}_${DateTime.now().millisecondsSinceEpoch}.enc.bak';
        await localFile.copy('${backupDir.path}/$bakName');
      }

      await localFile.writeAsString(envelope, flush: true);
      nextEncrypted.add(vid);
      _viewUpdatedAtMs[vid] =
          remoteTs > 0 ? remoteTs : DateTime.now().millisecondsSinceEpoch;

      if (data['hideTitle'] == true) {
        nextHidden.add(vid);
      } else {
        nextHidden.remove(vid);
      }
      final hint = (data['hint'] ?? '').toString().trim();
      if (hint.isNotEmpty) {
        nextHints[vid] = hint;
      }
      changed = true;
    }

    if (changed) {
      encryptedViewsNotifier.value = nextEncrypted;
      hiddenTitleViewsNotifier.value = nextHidden;
      hintsNotifier.value = nextHints;
      await prefs.setStringList(_encryptedViewsKey, nextEncrypted.toList());
      await prefs.setStringList(_hiddenTitleViewsKey, nextHidden.toList());
      await _persistSyncMeta(prefs);
    }
    return changed;
  }

  /// Decrypts `<vault>/<viewId>.enc` using [password], marks [viewId] unlocked
  /// in the current session, and restores the decrypted document JSON while
  /// preserving title/icon/sidebar position cleanly.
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
    final rawMap = jsonDecode(plainText) as Map<String, dynamic>;
    final meta = rawMap.remove(_lockMetaKey) as Map<String, dynamic>?;

    _unlockedInSession.add(viewId);
    unlockedInSessionNotifier.value = Set<String>.from(_unlockedInSession);

    if (restoreLiveDoc) {
      final doc = Document.fromJson(rawMap);
      await _replaceDocumentContentInPlace(viewId: viewId, targetDoc: doc);

      final wasHiddenTitle = meta?['hideTitle'] == true;
      final savedTitle = meta?['originalTitle'] as String?;
      if (wasHiddenTitle && savedTitle != null && savedTitle.isNotEmpty) {
        await ViewBackendService.updateView(
          viewId: viewId,
          name: savedTitle,
        );
        clearLegacyRenameFlag(viewId);
      } else if (meta == null) {
        // Legacy `.enc` had no title metadata; if its name was overwritten to
        // 'Locked Note' earlier, do not guess—flag so user can rename manually.
        final currentView = await ViewBackendService.getView(viewId)
            .then((r) => r.fold<ViewPB?>((v) => v, (_) => null));
        if (currentView != null && currentView.name == 'Locked Note') {
          legacyRenameNeededNotifier.value = {
            ...legacyRenameNeededNotifier.value,
            viewId,
          };
        }
      }
    }

    return rawMap;
  }

  Future<void> _replaceDocumentContentInPlace({
    required String viewId,
    required Document targetDoc,
  }) async {
    final editor = NotelyActiveEditorRegistry.get(viewId);
    if (editor != null) {
      final txn = editor.transaction;
      if (editor.document.root.children.isNotEmpty) {
        txn.deleteNodes(editor.document.root.children.toList());
      }
      txn.insertNodes([0], targetDoc.root.children.toList());
      await editor.apply(txn);
      return;
    }

    final docService = DocumentService();
    final opened = await docService.openDocument(documentId: viewId);
    final existingDoc =
        opened.fold<Document?>((pb) => pb.toDocument(), (_) => null);
    if (existingDoc == null) return;

    final tempEditor = EditorState(document: existingDoc);
    final txn = tempEditor.transaction;
    if (existingDoc.root.children.isNotEmpty) {
      txn.deleteNodes(existingDoc.root.children.toList());
    }
    txn.insertNodes([0], targetDoc.root.children.toList());
    await TransactionAdapter(
      documentId: viewId,
      documentService: docService,
    ).apply(txn, tempEditor);
  }
}
