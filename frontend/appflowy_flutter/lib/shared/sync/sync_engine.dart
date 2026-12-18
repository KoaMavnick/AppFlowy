import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/notely_media_recorder_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/synced_block/synced_block_store.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/shared/sync/hlc.dart';
import 'package:appflowy/shared/sync/media_sync_queue.dart';
import 'package:appflowy/shared/sync/platform_sync_coordinator.dart';
import 'package:appflowy/shared/sync/sync_journal.dart';
import 'package:appflowy/shared/sync/sync_merge.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/shared/sync/sync_transport.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/device_id.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:appflowy/user/application/auth/notely_access_approval_service.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

typedef AuthSessionReader = Future<({String uid, String idToken})?> Function();

/// Unified offline-first multi-device sync engine for Notely.
///
/// Design invariants:
/// 1. Append-only per-user cloud change log (`users/{uid}/sync_changes`) +
///    single-doc watermark (`users/{uid}/sync_meta/head`).
/// 2. Durable local outbox + WAL (`SyncJournal`) with idempotent retries,
///    1.5s coalescing debounce, gzip compression & chunking.
/// 3. Never deletes data simply because it's absent remotely; deletions
///    propagate only via explicit 30-day tombstones.
/// 4. Structured stores merge deterministically per-field using HLCs;
///    counters merge via device-keyed PN-Counter maps; concurrent incompatible
///    edits emit non-destructive Conflict Copies surfaced in Conflict Center.
/// 5. Coordinates with Rust `firebase_sync.rs` CRDT engine via a local wake
///    signal file (`firebase_sync_wake.flag`) so Rust docs/folders/DBs wake
///    immediately on FCM pushes, snapshot listeners, and "Sync now".
class NotelySyncEngine {
  NotelySyncEngine({
    this.transportOverride,
    this.authSessionReaderOverride,
    this.authSessionRefresherOverride,
    this.prefsOverride,
    this.rootDirOverride,
    this.vaultDirOverride,
    this.deviceIdOverride,
    this.deviceNameOverride,
    this.onRemoteApplied,
  });

  static final NotelySyncEngine instance = NotelySyncEngine();

  final SyncCloudTransport? transportOverride;
  final AuthSessionReader? authSessionReaderOverride;
  final AuthSessionReader? authSessionRefresherOverride;
  final SharedPreferences? prefsOverride;
  final Directory? rootDirOverride;
  final Directory? vaultDirOverride;
  final String? deviceIdOverride;
  final String? deviceNameOverride;
  final Future<void> Function(Set<SyncItemType> updatedTypes)? onRemoteApplied;

  final ValueNotifier<SyncStatusSnapshot> statusNotifier =
      ValueNotifier<SyncStatusSnapshot>(const SyncStatusSnapshot());
  final ValueNotifier<List<ConflictCopyRecord>> conflictsNotifier =
      ValueNotifier<List<ConflictCopyRecord>>(const []);
  final ValueNotifier<List<SyncErrorEntry>> errorsNotifier =
      ValueNotifier<List<SyncErrorEntry>>(const []);
  final ValueNotifier<List<SyncDeviceInfo>> devicesNotifier =
      ValueNotifier<List<SyncDeviceInfo>>(const []);

  SyncJournal? _journal;
  MediaSyncQueue? _mediaQueue;
  SyncCloudTransport? _cachedTransport;
  Timer? _pollTimer;
  Timer? _debounceTimer;
  bool _running = false;
  bool _syncInFlight = false;
  bool _appFocused = true;
  String? _activeUid;

  // Store preference keys covered by Dart structured sync.
  static const String _tasksKey = ProductivityStore.tasksPrefsKey;
  static const String _habitsKey = ProductivityStore.habitsPrefsKey;
  static const String _countersKey = ProductivityStore.countersPrefsKey;
  static const String _projectsKey = 'notely_writing_projects_v1';
  static const String _sheetsIndexKey = NotelySheetRegistry.prefsKey;
  static const String _calendarEventsKey = 'notely_calendar_events_v1';
  static const String _templatesKey = 'notely_custom_templates_v1';
  static const String _recordingsKey =
      NotelyMediaRecorderService.recordingsManifestKey;
  static const String _customThemesKey = 'notely_custom_themes_v1';
  static const String _curatedAccentKey = 'notely_curated_accent_v1';
  static const String _syncedBlockPrefix = 'notely_synced_block_';
  static const String _vaultEncryptedIdsKey = 'notely_encrypted_view_ids_v1';
  static const String _vaultHiddenIdsKey = 'notely_hidden_title_view_ids_v1';
  static const String _vaultMetaKey = 'notely_vault_sync_meta_v1';

  Duration get currentPollInterval =>
      _appFocused ? const Duration(seconds: 15) : const Duration(seconds: 60);

  SyncJournal? get journal => _journal;
  MediaSyncQueue? get mediaQueue => _mediaQueue;

  Future<({String uid, String idToken})?> _readAuthSession() async {
    if (authSessionReaderOverride != null) {
      return authSessionReaderOverride!();
    }
    try {
      final auth = getIt<AuthService>();
      if (auth is! FirebaseAuthService) return null;
      final session = await auth.readSavedSession();
      if (session == null || !session.isValid) return null;
      return (uid: session.uid, idToken: session.idToken);
    } catch (_) {
      return null;
    }
  }

  Future<({String uid, String idToken})?> _forceRefreshAuthSession() async {
    if (authSessionRefresherOverride != null) {
      return authSessionRefresherOverride!();
    }
    if (authSessionReaderOverride != null) {
      return null;
    }
    try {
      final auth = getIt<AuthService>();
      if (auth is! FirebaseAuthService) return null;
      final refreshed = await auth.forceRefreshSession();
      if (refreshed == null || !refreshed.isValid) return null;
      return (uid: refreshed.uid, idToken: refreshed.idToken);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _diagnoseUnauthorizedSyncError({
    required ({String uid, String idToken}) session,
    required SyncTransportException error,
    required bool refreshFailed,
  }) async {
    if (refreshFailed && error.statusCode == 401) {
      return 'Cloud sync session expired (401) and token refresh failed. Please re-verify sign-in.';
    }
    if (error.statusCode != 403 || authSessionReaderOverride != null) {
      return null;
    }
    try {
      final auth = getIt<AuthService>();
      if (auth is! FirebaseAuthService) return null;
      final check = await auth.approvalService.verifyOrRequestAccess(
        uid: session.uid,
        idToken: session.idToken,
        submitRequestIfUnapproved: false,
      );
      return switch (check.status) {
        AccessApprovalStatus.pendingApproval =>
          'Cloud sync blocked (403): This account is awaiting owner approval in Settings -> Account.',
        AccessApprovalStatus.rejected =>
          'Cloud sync blocked (403): Access was declined by the workspace owner.',
        AccessApprovalStatus.approved =>
          'Cloud sync permission denied (403) even with an approved session. Ensure latest firestore.rules are deployed to ${FirebaseConfig.projectId}. (${error.message})',
        AccessApprovalStatus.unknownOffline => null,
      };
    } catch (_) {
      return null;
    }
  }

  SyncCloudTransport _resolveTransport() {
    if (transportOverride != null) return transportOverride!;
    return _cachedTransport ??=
        FirestoreSyncTransport(projectId: FirebaseConfig.projectId);
  }

  Future<SyncJournal?> _ensureInitialized({bool forceReload = false}) async {
    final session = await _readAuthSession();
    if (session == null) {
      statusNotifier.value = statusNotifier.value.copyWith(
        kind: SyncStateKind.signedOut,
        pendingOutboxCount: 0,
        clearError: true,
      );
      return null;
    }

    if (forceReload || _journal == null || _activeUid != session.uid) {
      _activeUid = session.uid;
      final devId = deviceIdOverride ?? await getDeviceId();
      _journal = SyncJournal(
        uid: session.uid,
        deviceId: devId,
        rootDirOverride: rootDirOverride,
      );
      await _journal!.load();

      _mediaQueue = MediaSyncQueue(
        uid: session.uid,
        rootDirOverride: rootDirOverride,
        authTokenLoader: () async => (await _readAuthSession())?.idToken,
      );
      _mediaQueue!.wifiOnly = _journal!.wifiOnlyMedia;
      await _mediaQueue!.load();
    }
    _publishJournalNotifiers();
    return _journal;
  }

  void _publishJournalNotifiers({SyncStateKind? overrideKind, String? error}) {
    final j = _journal;
    if (j == null) return;
    conflictsNotifier.value = List.unmodifiable(j.conflicts);
    errorsNotifier.value = List.unmodifiable(j.errors);
    devicesNotifier.value = List.unmodifiable(j.devices.values);

    final unresolved = j.conflicts.where((c) => !c.resolved).length;
    final current = statusNotifier.value;
    final nextKind = overrideKind ??
        (j.paused
            ? SyncStateKind.paused
            : (_syncInFlight ? SyncStateKind.syncing : current.kind));
    statusNotifier.value = current.copyWith(
      kind: nextKind,
      lastSuccessMs: j.lastSuccessMs,
      pendingOutboxCount: j.outbox.length,
      pendingMediaCount: _mediaQueue?.pendingCount ?? 0,
      unresolvedConflicts: unresolved,
      paused: j.paused,
      wifiOnlyMedia: j.wifiOnlyMedia,
      keepInTrayOnClose: j.keepInTrayOnClose,
      lastError: error,
      clearError: error == null && nextKind != SyncStateKind.error,
    );
  }

  Future<void> start() async {
    if (_running) return;
    _running = true;
    await _ensureInitialized();
    unawaited(PlatformSyncCoordinator.instance.start());
    unawaited(syncNow());
    _reschedulePolling();
  }

  void stop() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _running = false;
    unawaited(PlatformSyncCoordinator.instance.stop());
  }

  void setAppFocused(bool focused) {
    if (_appFocused == focused) return;
    _appFocused = focused;
    if (_running) {
      _reschedulePolling();
      if (focused) {
        unawaited(syncNow());
      }
    }
  }

  void _reschedulePolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      currentPollInterval,
      (_) => unawaited(syncNow()),
    );
  }

  /// Coalesces rapid local edits (1.5s debounce) into one durable outbox push.
  void notifyLocalChange() {
    if (!_running) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      const Duration(milliseconds: 1500),
      () => unawaited(syncNow()),
    );
  }

  /// Triggered immediately when an Android Firestore snapshot listener or
  /// silent FCM data notification signals remote head changes.
  Future<void> wakeFromRemotePush() async {
    await _signalRustWakeFlag();
    await syncNow(skipHeadCheck: true);
  }

  Future<void> _signalRustWakeFlag() async {
    try {
      if (rootDirOverride != null) {
        final f = File(p.join(rootDirOverride!.path, 'firebase_sync_wake.flag'));
        await f.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
      }
    } catch (_) {}
  }

  Future<void> setPaused(bool paused) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    j.paused = paused;
    await j.saveState();
    _publishJournalNotifiers(
      overrideKind: paused ? SyncStateKind.paused : SyncStateKind.synced,
    );
    if (!paused) {
      unawaited(syncNow());
    }
  }

  Future<void> setWifiOnlyMedia(bool value) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    j.wifiOnlyMedia = value;
    _mediaQueue?.wifiOnly = value;
    await j.saveState();
    _publishJournalNotifiers();
  }

  Future<void> setKeepInTrayOnClose(bool value) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    j.keepInTrayOnClose = value;
    await j.saveState();
    _publishJournalNotifiers();
  }

  /// Explicitly records a local deletion tombstone so peer & stale devices
  /// delete the item instead of resurrecting it.
  Future<void> recordLocalDeletion({
    required String itemId,
    required SyncItemType itemType,
  }) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    await j.enqueueLocalChange(
      itemId: itemId,
      itemType: itemType,
      op: SyncOp.delete,
    );
    _publishJournalNotifiers();
  }

  Future<void> flushOutboxBeforeExit() async {
    await syncNow(forceFlushOutbox: true);
  }

  /// Computes what would be uploaded, downloaded & conflicted with ZERO side
  /// effects on local stores or cloud state.
  Future<SyncDryRunReport?> dryRunSync() async {
    final j = await _ensureInitialized();
    final session = await _readAuthSession();
    if (j == null || session == null) return null;

    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    await _scanLocalStoresIntoOutbox(j, prefs);
    final localMap = await _snapshotLocalItemsByKey(prefs);
    final transport = _resolveTransport();

    final collectedRemote = <SyncChangeRecord>[];
    var cursor = j.lastAppliedHlc;
    for (var i = 0; i < 20; i++) {
      final page = await transport.fetchChangesAfter(
        uid: session.uid,
        idToken: session.idToken,
        afterHlc: cursor,
      );
      collectedRemote.addAll(page.changes);
      if (!page.hasMore || page.nextAfterHlc == cursor) break;
      cursor = page.nextAfterHlc;
    }

    final backupPath = await j.ensurePreSyncBackup(
      prefsOverride: prefs,
      vaultDirOverride: vaultDirOverride,
    );
    return j.buildDryRunReport(
      remoteChanges: collectedRemote,
      localSnapshotByKey: localMap,
      backupPath: backupPath,
    );
  }

  Future<SyncStatusSnapshot> syncNow({
    http.Client? clientOverride,
    bool skipHeadCheck = false,
    bool forceFlushOutbox = false,
    bool runReconcile = false,
  }) async {
    if (_syncInFlight) return statusNotifier.value;
    var session = await _readAuthSession();
    if (session == null) {
      statusNotifier.value = statusNotifier.value.copyWith(
        kind: SyncStateKind.signedOut,
        pendingOutboxCount: 0,
      );
      return statusNotifier.value;
    }

    final j = await _ensureInitialized();
    if (j == null) return statusNotifier.value;

    if (j.paused && !forceFlushOutbox) {
      _publishJournalNotifiers(overrideKind: SyncStateKind.paused);
      return statusNotifier.value;
    }

    _syncInFlight = true;
    _publishJournalNotifiers(overrideKind: SyncStateKind.syncing);

    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    final transport = clientOverride != null && transportOverride == null
        ? FirestoreSyncTransport(
            projectId: FirebaseConfig.projectId,
            clientFactory: () => clientOverride,
          )
        : _resolveTransport();

    try {
      try {
        await _executeSyncCycle(
          j: j,
          prefs: prefs,
          transport: transport,
          session: session,
          skipHeadCheck: skipHeadCheck,
          forceFlushOutbox: forceFlushOutbox,
          runReconcile: runReconcile,
        );
      } on SyncTransportException catch (firstErr) {
        if (!firstErr.isUnauthorized) rethrow;
        final refreshed = await _forceRefreshAuthSession();
        if (refreshed != null) {
          session = refreshed;
          try {
            await _executeSyncCycle(
              j: j,
              prefs: prefs,
              transport: transport,
              session: refreshed,
              skipHeadCheck: skipHeadCheck,
              forceFlushOutbox: forceFlushOutbox,
              runReconcile: runReconcile,
            );
            return statusNotifier.value;
          } on SyncTransportException catch (retryErr) {
            if (!retryErr.isUnauthorized) rethrow;
            final diagnosed = await _diagnoseUnauthorizedSyncError(
              session: refreshed,
              error: retryErr,
              refreshFailed: false,
            );
            throw SyncTransportException(
              diagnosed ?? retryErr.message,
              statusCode: retryErr.statusCode,
              isUnauthorized: true,
            );
          }
        }
        final diagnosed = await _diagnoseUnauthorizedSyncError(
          session: session,
          error: firstErr,
          refreshFailed: true,
        );
        if (diagnosed != null) {
          throw SyncTransportException(
            diagnosed,
            statusCode: firstErr.statusCode,
            isUnauthorized: true,
          );
        }
        rethrow;
      }
      return statusNotifier.value;
    } on SyncTransportException catch (e) {
      if (e.isOffline) {
        // Always capture offline local edits into the durable outbox even when
        // fetchHead fails offline before reaching step 3.
        try {
          await _scanLocalStoresIntoOutbox(j, prefs);
        } catch (_) {}
      }
      await j.recordError(e.message, code: 'http_${e.statusCode}');
      _publishJournalNotifiers(
        overrideKind: e.isOffline ? SyncStateKind.offline : SyncStateKind.error,
        error: e.message,
      );
      return statusNotifier.value;
    } catch (e) {
      final msg = 'Sync error: $e';
      await j.recordError(msg, code: 'unexpected');
      _publishJournalNotifiers(
        overrideKind: SyncStateKind.error,
        error: msg,
      );
      return statusNotifier.value;
    } finally {
      _syncInFlight = false;
    }
  }

  Future<void> _executeSyncCycle({
    required SyncJournal j,
    required SharedPreferences prefs,
    required SyncCloudTransport transport,
    required ({String uid, String idToken}) session,
    required bool skipHeadCheck,
    required bool forceFlushOutbox,
    required bool runReconcile,
  }) async {
    // 0. Automatic timestamped backup before first sync under v2 engine.
    await j.ensurePreSyncBackup(
      prefsOverride: prefs,
      vaultDirOverride: vaultDirOverride,
    );

    // 1. Fetch remote head watermark (1 read when idle!).
    SyncHeadMetadata? remoteHead;
    if (!forceFlushOutbox) {
      remoteHead = await transport.fetchHead(
        uid: session.uid,
        idToken: session.idToken,
      );
    }

    // 2. Pull & apply incremental change feed page-by-page (resumable) FIRST
    // so remote deletes/updates land cleanly before local dirty scanning.
    final remoteLatestHlc = remoteHead?.latestHlc ?? '';
    final needPull = skipHeadCheck ||
        !j.bootstrapComplete ||
        (remoteLatestHlc.isNotEmpty &&
            (j.lastAppliedHlc.isEmpty ||
                HlcTimestamp.parseOrZero(remoteLatestHlc) >
                    HlcTimestamp.parseOrZero(j.lastAppliedHlc)));

    final touchedTypes = <SyncItemType>{};
    if (needPull && !forceFlushOutbox) {
      await _pullPagesAndApply(
        j: j,
        prefs: prefs,
        transport: transport,
        uid: session.uid,
        idToken: session.idToken,
        remoteHead: remoteHead,
        touchedTypes: touchedTypes,
      );
    }

    // 3. Scan all local stores and coalesce changed items into durable Outbox.
    await _scanLocalStoresIntoOutbox(j, prefs);

    // 4. Drain all ready local Outbox batches (25 items/batch) with
    // coalescing, compression & retry. Advance each record's feed delivery
    // HLC past remoteHead.latestHlc (while keeping original per-field edit
    // HLCs in `fieldHlc`) so late-pushed offline edits are never skipped by
    // peers whose read cursor already moved ahead.
    var batchesPushed = 0;
    while (batchesPushed < 40) {
      final rawBatch = j.readyOutboxBatch(
        ignoreBackoff: skipHeadCheck || forceFlushOutbox,
      );
      if (rawBatch.isEmpty) break;
      batchesPushed++;
      if (remoteHead != null && remoteHead.latestHlc.isNotEmpty) {
        j.clock.receive(HlcTimestamp.parseOrZero(remoteHead.latestHlc));
      }
      final headHlcParsed =
          HlcTimestamp.parseOrZero(remoteHead?.latestHlc ?? '');
      final readyBatch = rawBatch.map((rec) {
        final recParsed = HlcTimestamp.parseOrZero(rec.hlc);
        if (headHlcParsed.physicalMs > 0 && recParsed <= headHlcParsed) {
          return rec.copyWith(hlc: j.clock.tick().encode());
        }
        return rec;
      }).toList();
      try {
        final currentLocalCounts = await _computeLocalCountsByType(prefs);
        final nextHeadHlc = _maxHlcString(
          remoteHead?.latestHlc ?? '',
          j.clock.current.encode(),
        );
        final nextHead = SyncHeadMetadata(
          latestHlc: nextHeadHlc,
          changeCount: (remoteHead?.changeCount ?? 0) + readyBatch.length,
          countsByType: currentLocalCounts,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          lastDeviceId: j.deviceId,
        );
        final devInfo = SyncDeviceInfo(
          deviceId: j.deviceId,
          name: deviceNameOverride ??
              '${Platform.operatingSystem} (${j.deviceId.substring(0, j.deviceId.length > 8 ? 8 : j.deviceId.length)})',
          platform: Platform.operatingSystem,
          lastSeenMs: DateTime.now().millisecondsSinceEpoch,
          isCurrent: true,
        );
        await transport.pushChangeBatch(
          uid: session.uid,
          idToken: session.idToken,
          batch: readyBatch,
          nextHead: nextHead,
          currentDevice: devInfo,
        );
        await j.markOutboxAcked(readyBatch);
        remoteHead = nextHead;
      } on SyncTransportException catch (e) {
        await j.scheduleOutboxRetry(readyBatch, e.message);
        rethrow;
      }
    }

    // 5. Refresh live stores/notifiers for any updated types without blocking UI.
    if (touchedTypes.isNotEmpty) {
      await _refreshLiveStores(touchedTypes);
      if (onRemoteApplied != null) {
        await onRemoteApplied!(touchedTypes);
      }
    }

    // 6. Media queue & periodic reconciliation (app start + daily).
    await _mediaQueue?.processQueue();

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (runReconcile ||
        nowMs - j.lastReconcileMs >= const Duration(hours: 24).inMilliseconds) {
      final report = await reconcile(
        transport: transport,
        uid: session.uid,
        idToken: session.idToken,
        remoteHead: remoteHead,
        prefs: prefs,
      );
      statusNotifier.value = statusNotifier.value.copyWith(lastReconcile: report);
    }

    // Periodically refresh device registry cleanly.
    if (nowMs - j.lastSuccessMs > 60000 || j.devices.isEmpty) {
      try {
        final devs = await transport.listDevices(
          uid: session.uid,
          idToken: session.idToken,
          currentDeviceId: j.deviceId,
        );
        if (devs.isNotEmpty) {
          await j.updateDeviceRegistry(devs);
        }
      } catch (_) {}
    }

    j.lastSuccessMs = nowMs;
    await j.compactExpiredTombstones(nowMs: nowMs);
    await j.saveState();
    _publishJournalNotifiers(overrideKind: SyncStateKind.synced);
  }

  Future<void> _pullPagesAndApply({
    required SyncJournal j,
    required SharedPreferences prefs,
    required SyncCloudTransport transport,
    required String uid,
    required String idToken,
    required SyncHeadMetadata? remoteHead,
    required Set<SyncItemType> touchedTypes,
  }) async {
    var cursor = j.bootstrapComplete ? j.lastAppliedHlc : j.bootstrapPageToken;
    var pagesFetched = 0;

    while (true) {
      final page = await transport.fetchChangesAfter(
        uid: uid,
        idToken: idToken,
        afterHlc: cursor,
      );
      pagesFetched++;

      if (page.changes.isEmpty) {
        j.bootstrapComplete = true;
        j.bootstrapPageToken = cursor;
        await j.flushInboxState();
        break;
      }

      await _applyChangeBatchTransactional(
        j: j,
        prefs: prefs,
        changes: page.changes,
        touchedTypes: touchedTypes,
      );

      cursor = page.nextAfterHlc;
      j.bootstrapPageToken = cursor;
      final headHlc = remoteHead?.latestHlc ?? '';
      if (!page.hasMore) {
        j.bootstrapComplete = true;
      }
      final progress = _estimateProgress(
        cursor: cursor,
        headHlc: headHlc,
        done: j.bootstrapComplete,
      );
      statusNotifier.value = statusNotifier.value.copyWith(
        isBootstrapping: !j.bootstrapComplete,
        bootstrapProgress: progress,
      );
      await j.flushInboxState();

      // Yield cleanly between pages so UI never stutters.
      await Future<void>.delayed(Duration.zero);

      if (!page.hasMore || cursor == '' || pagesFetched >= 50) {
        break;
      }
    }
  }

  double _estimateProgress({
    required String cursor,
    required String headHlc,
    required bool done,
  }) {
    if (done) return 1.0;
    if (headHlc.isEmpty || cursor.isEmpty) return 0.1;
    final cMs = HlcTimestamp.parseOrZero(cursor).physicalMs;
    final hMs = HlcTimestamp.parseOrZero(headHlc).physicalMs;
    if (hMs <= 0) return 0.5;
    return (cMs / hMs).clamp(0.05, 0.99);
  }

  Future<void> _applyChangeBatchTransactional({
    required SyncJournal j,
    required SharedPreferences prefs,
    required List<SyncChangeRecord> changes,
    required Set<SyncItemType> touchedTypes,
  }) async {
    for (final rawRec in changes) {
      if (j.isAlreadyApplied(rawRec.changeId)) {
        continue;
      }

      final assembled = j.acceptChunkAndReassemble(rawRec);
      if (assembled == null) {
        await j.recordAppliedChange(rawRec);
        continue;
      }

      final rec = SyncMergeEngine.unpackPayloadFromWire(assembled);

      // Ignore own echo ONLY after idempotency cursor advances.
      if (rec.deviceId == j.deviceId) {
        await j.recordAppliedChange(rec);
        continue;
      }

      if (rec.op == SyncOp.delete) {
        await _applyRemoteDelete(j: j, prefs: prefs, rec: rec);
        await j.clearSyncedHash(rec.compositeKey);
        touchedTypes.add(rec.itemType);
        await j.recordAppliedChange(rec);
        continue;
      }

      if (j.isTombstonedAt(rec.compositeKey, rec.hlc)) {
        await j.recordAppliedChange(rec);
        continue;
      }

      await _applyRemoteUpsert(
        j: j,
        prefs: prefs,
        rec: rec,
      );
      touchedTypes.add(rec.itemType);
      await j.recordAppliedChange(rec);
    }
  }

  Future<void> _applyRemoteDelete({
    required SyncJournal j,
    required SharedPreferences prefs,
    required SyncChangeRecord rec,
  }) async {
    switch (rec.itemType) {
      case SyncItemType.task:
        await _removeItemFromListPref(prefs, _tasksKey, rec.itemId);
      case SyncItemType.habit:
        await _removeItemFromListPref(prefs, _habitsKey, rec.itemId);
      case SyncItemType.counter:
        await _removeItemFromListPref(prefs, _countersKey, rec.itemId);
      case SyncItemType.writingProject:
        await _removeItemFromListPref(prefs, _projectsKey, rec.itemId);
      case SyncItemType.sheet:
        await _removeSheetPref(prefs, rec.itemId);
      case SyncItemType.calendarEvent:
        await _removeItemFromListPref(prefs, _calendarEventsKey, rec.itemId);
      case SyncItemType.userTemplate:
        await _removeItemFromListPref(prefs, _templatesKey, rec.itemId);
      case SyncItemType.syncedBlock:
        await prefs.remove('$_syncedBlockPrefix${rec.itemId}');
      case SyncItemType.securityVault:
        await _removeVaultEntry(prefs, rec.itemId);
      case SyncItemType.recordingManifest:
        await _removeItemFromListPref(prefs, _recordingsKey, rec.itemId);
      default:
        break;
    }
  }

  Future<void> _applyRemoteUpsert({
    required SyncJournal j,
    required SharedPreferences prefs,
    required SyncChangeRecord rec,
  }) async {
    final hasPendingLocal =
        j.outbox.any((o) => o.compositeKey == rec.compositeKey);
    final localClocks = j.fieldClocksFor(rec.compositeKey);

    switch (rec.itemType) {
      case SyncItemType.task:
      case SyncItemType.calendarEvent:
      case SyncItemType.userTemplate:
      case SyncItemType.recordingManifest:
        final key = switch (rec.itemType) {
          SyncItemType.task => _tasksKey,
          SyncItemType.calendarEvent => _calendarEventsKey,
          SyncItemType.userTemplate => _templatesKey,
          SyncItemType.recordingManifest => _recordingsKey,
          _ => _tasksKey,
        };
        await _mergeListItemPref(
          j: j,
          prefs: prefs,
          prefKey: key,
          itemId: rec.itemId,
          localClocks: localClocks,
          rec: rec,
          merger: (local) => SyncMergeEngine.mergePerField(
            local: local,
            localFieldClocks: localClocks,
            remote: rec.payload,
            remoteFieldClocks: rec.fieldHlc,
            fallbackRemoteHlc: rec.hlc,
          ),
        );
      case SyncItemType.habit:
        await _mergeListItemPref(
          j: j,
          prefs: prefs,
          prefKey: _habitsKey,
          itemId: rec.itemId,
          localClocks: localClocks,
          rec: rec,
          merger: (local) => SyncMergeEngine.mergeHabit(
            local: local,
            localFieldClocks: localClocks,
            remote: rec.payload,
            remoteFieldClocks: rec.fieldHlc,
            fallbackRemoteHlc: rec.hlc,
          ),
        );
      case SyncItemType.counter:
        await _mergeListItemPref(
          j: j,
          prefs: prefs,
          prefKey: _countersKey,
          itemId: rec.itemId,
          localClocks: localClocks,
          rec: rec,
          merger: (local) => SyncMergeEngine.mergeCounter(
            local: local,
            localFieldClocks: localClocks,
            remote: rec.payload,
            remoteFieldClocks: rec.fieldHlc,
            fallbackRemoteHlc: rec.hlc,
          ),
        );
      case SyncItemType.writingProject:
        await _mergeListItemPref(
          j: j,
          prefs: prefs,
          prefKey: _projectsKey,
          itemId: rec.itemId,
          localClocks: localClocks,
          rec: rec,
          merger: (local) => SyncMergeEngine.mergeWritingProject(
            local: local,
            localFieldClocks: localClocks,
            remote: rec.payload,
            remoteFieldClocks: rec.fieldHlc,
            localDeviceId: j.deviceId,
            remoteDeviceId: rec.deviceId,
            localHlc: j.clock.current.encode(),
            remoteHlc: rec.hlc,
            hasPendingLocalEdit: hasPendingLocal,
          ),
        );
      case SyncItemType.sheet:
        await _applyRemoteSheet(
          j: j,
          prefs: prefs,
          localClocks: localClocks,
          rec: rec,
          hasPendingLocal: hasPendingLocal,
        );
      case SyncItemType.syncedBlock:
        await _applyRemoteSyncedBlock(j: j, prefs: prefs, rec: rec);
      case SyncItemType.securityVault:
        await _applyRemoteVaultEntry(
          j: j,
          prefs: prefs,
          localClocks: localClocks,
          rec: rec,
          hasPendingLocal: hasPendingLocal,
        );
      case SyncItemType.appearance:
        await _applyRemoteAppearance(
          j: j,
          prefs: prefs,
          localClocks: localClocks,
          rec: rec,
        );
      case SyncItemType.mediaBlob:
        await _mediaQueue?.registerRemoteMedia(
          mediaId: rec.itemId,
          sha256Hex: (rec.payload['sha256'] ?? '').toString(),
          remotePath: (rec.payload['remotePath'] ?? '').toString(),
          fileName: (rec.payload['fileName'] ?? rec.itemId).toString(),
          byteSize: (rec.payload['byteSize'] as num?)?.toInt() ?? 0,
          hlc: rec.hlc,
          mimeType: (rec.payload['mimeType'] ?? 'application/octet-stream')
              .toString(),
        );
      default:
        break;
    }
  }

  /// Marks [rec.compositeKey] as already matching cloud state only if the
  /// post-merge local result equals [rec.payload]; otherwise clears the hash so
  /// any preserved local increments/fields are uploaded on the scan step.
  Future<void> _updateHashAfterMerge(
    SyncJournal j,
    SyncChangeRecord rec,
    Map<String, dynamic> merged,
  ) async {
    final mergedHash =
        j.computeSha256({'op': SyncOp.upsert.id, 'payload': merged});
    final remoteHash =
        j.computeSha256({'op': SyncOp.upsert.id, 'payload': rec.payload});
    if (mergedHash == remoteHash) {
      await j.markSyncedHash(rec.compositeKey, SyncOp.upsert, merged);
    } else {
      await j.clearSyncedHash(rec.compositeKey);
    }
  }

  Future<void> _mergeListItemPref({
    required SyncJournal j,
    required SharedPreferences prefs,
    required String prefKey,
    required String itemId,
    required Map<String, String> localClocks,
    required SyncChangeRecord rec,
    required MergeOutcome Function(Map<String, dynamic> local) merger,
  }) async {
    final list = _decodeMapList(prefs.getString(prefKey));
    final idx = list.indexWhere((m) => (m['id'] ?? '').toString() == itemId);
    if (idx < 0) {
      final inserted = Map<String, dynamic>.from(rec.payload);
      list.add(inserted);
      final initClocks = Map<String, String>.from(rec.fieldHlc);
      for (final k in rec.payload.keys) {
        initClocks.putIfAbsent(k, () => rec.hlc);
      }
      await j.setFieldClocks(rec.compositeKey, initClocks);
      await j.markSyncedHash(rec.compositeKey, SyncOp.upsert, inserted);
      await prefs.setString(prefKey, jsonEncode(list));
      return;
    }

    final outcome = merger(list[idx]);
    if (outcome.conflictCopy != null) {
      await j.addConflict(outcome.conflictCopy!);
    }
    await j.setFieldClocks(rec.compositeKey, outcome.updatedFieldClocks);
    if (outcome.changed) {
      list[idx] = outcome.merged;
      await prefs.setString(prefKey, jsonEncode(list));
    }
    await _updateHashAfterMerge(j, rec, outcome.merged);
  }

  Future<void> _removeItemFromListPref(
    SharedPreferences prefs,
    String prefKey,
    String itemId,
  ) async {
    final list = _decodeMapList(prefs.getString(prefKey));
    final before = list.length;
    list.removeWhere((m) => (m['id'] ?? '').toString() == itemId);
    if (list.length != before) {
      await prefs.setString(prefKey, jsonEncode(list));
    }
  }

  Future<void> _applyRemoteSheet({
    required SyncJournal j,
    required SharedPreferences prefs,
    required Map<String, String> localClocks,
    required SyncChangeRecord rec,
    required bool hasPendingLocal,
  }) async {
    final indexMap = _decodeSheetIndex(prefs.getString(_sheetsIndexKey));
    final existing = indexMap[rec.itemId];
    if (existing == null) {
      final inserted = Map<String, dynamic>.from(rec.payload);
      indexMap[rec.itemId] = inserted;
      await prefs.setString(_sheetsIndexKey, jsonEncode(indexMap));
      await j.setFieldClocks(rec.compositeKey, rec.fieldHlc);
      await j.markSyncedHash(rec.compositeKey, SyncOp.upsert, inserted);
      return;
    }
    final outcome = SyncMergeEngine.mergeWithConflictCopyFallback(
      itemType: SyncItemType.sheet,
      itemId: rec.itemId,
      title: (existing['title'] ?? rec.payload['title'] ?? 'Sheet').toString(),
      local: existing,
      localFieldClocks: localClocks,
      remote: rec.payload,
      remoteFieldClocks: rec.fieldHlc,
      localDeviceId: j.deviceId,
      remoteDeviceId: rec.deviceId,
      localHlc: j.clock.current.encode(),
      remoteHlc: rec.hlc,
      hasPendingLocalEdit: hasPendingLocal,
    );
    if (outcome.conflictCopy != null) {
      await j.addConflict(outcome.conflictCopy!);
    }
    await j.setFieldClocks(rec.compositeKey, outcome.updatedFieldClocks);
    if (outcome.changed) {
      indexMap[rec.itemId] = outcome.merged;
      await prefs.setString(_sheetsIndexKey, jsonEncode(indexMap));
    }
    await _updateHashAfterMerge(j, rec, outcome.merged);
  }

  Future<void> _removeSheetPref(SharedPreferences prefs, String sheetId) async {
    final indexMap = _decodeSheetIndex(prefs.getString(_sheetsIndexKey));
    if (indexMap.remove(sheetId) != null) {
      await prefs.setString(_sheetsIndexKey, jsonEncode(indexMap));
    }
  }

  Future<void> _applyRemoteSyncedBlock({
    required SyncJournal j,
    required SharedPreferences prefs,
    required SyncChangeRecord rec,
  }) async {
    final key = '$_syncedBlockPrefix${rec.itemId}';
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      await prefs.setString(key, jsonEncode(rec.payload));
      await j.markSyncedHash(rec.compositeKey, SyncOp.upsert, rec.payload);
      return;
    }
    final localMap = (jsonDecode(raw) as Map).cast<String, dynamic>();
    final lRev = (localMap['revision'] as num?)?.toInt() ?? 0;
    final rRev = (rec.payload['revision'] as num?)?.toInt() ?? 0;
    final outcome = SyncMergeEngine.mergePerField(
      local: localMap,
      localFieldClocks: j.fieldClocksFor(rec.compositeKey),
      remote: rec.payload,
      remoteFieldClocks: rec.fieldHlc,
      fallbackRemoteHlc: rec.hlc,
    );
    if (outcome.changed || rRev > lRev) {
      await prefs.setString(key, jsonEncode(outcome.merged));
      await j.setFieldClocks(rec.compositeKey, outcome.updatedFieldClocks);
    }
    await _updateHashAfterMerge(j, rec, outcome.merged);
  }

  Future<void> _applyRemoteVaultEntry({
    required SyncJournal j,
    required SharedPreferences prefs,
    required Map<String, String> localClocks,
    required SyncChangeRecord rec,
    required bool hasPendingLocal,
  }) async {
    // Ciphertext-only envelope: never uploads/requires password on server.
    final envelope = (rec.payload['envelope'] ?? '').toString();
    if (envelope.isEmpty) return;

    final encFile = await SecurityVaultService.instance.vaultEnvelopeFile(
      rec.itemId,
      dirOverride: vaultDirOverride,
    );
    if (await encFile.exists() && hasPendingLocal) {
      final localEnv = await encFile.readAsString();
      if (localEnv != envelope) {
        final conflict = ConflictCopyRecord(
          conflictId: 'vault_${rec.itemId}_${rec.hlc}',
          itemId: rec.itemId,
          itemType: SyncItemType.securityVault,
          title: 'Locked Page ${rec.itemId}',
          localDeviceId: j.deviceId,
          remoteDeviceId: rec.deviceId,
          localHlc: j.clock.current.encode(),
          remoteHlc: rec.hlc,
          localSummary: 'Encrypted AES-256-GCM payload (local version)',
          remoteSummary: 'Encrypted AES-256-GCM payload (remote version)',
          localPayload: {'envelope': localEnv},
          remotePayload: Map<String, dynamic>.from(rec.payload),
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        await j.addConflict(conflict);
        if (HlcTimestamp.parseOrZero(rec.hlc) <=
            HlcTimestamp.parseOrZero(localClocks['envelope'])) {
          return;
        }
      }
    }

    await encFile.writeAsString(envelope, flush: true);
    await j.setFieldClocks(rec.compositeKey, {'envelope': rec.hlc});
    await j.markSyncedHash(rec.compositeKey, SyncOp.upsert, rec.payload);

    // Sync view lock list, hidden-title list & non-secret lock metadata cleanly.
    final encryptedIds =
        prefs.getStringList(_vaultEncryptedIdsKey)?.toSet() ?? <String>{};
    encryptedIds.add(rec.itemId);
    await prefs.setStringList(_vaultEncryptedIdsKey, encryptedIds.toList());

    final hiddenIds =
        prefs.getStringList(_vaultHiddenIdsKey)?.toSet() ?? <String>{};
    if (rec.payload['hideTitle'] == true) {
      hiddenIds.add(rec.itemId);
    } else {
      hiddenIds.remove(rec.itemId);
    }
    await prefs.setStringList(_vaultHiddenIdsKey, hiddenIds.toList());

    final rawMeta = prefs.getString(_vaultMetaKey);
    final meta = rawMeta != null && rawMeta.isNotEmpty
        ? (jsonDecode(rawMeta) as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    meta[rec.itemId] = {
      'hideTitle': rec.payload['hideTitle'] == true,
      if ((rec.payload['hint'] ?? '').toString().isNotEmpty)
        'hint': rec.payload['hint'].toString(),
      'updatedAtMs': rec.payload['updatedAtMs'] ??
          DateTime.now().millisecondsSinceEpoch,
    };
    await prefs.setString(_vaultMetaKey, jsonEncode(meta));
  }

  Future<void> _removeVaultEntry(SharedPreferences prefs, String viewId) async {
    final encrypted =
        prefs.getStringList(_vaultEncryptedIdsKey)?.toList() ?? <String>[];
    encrypted.remove(viewId);
    await prefs.setStringList(_vaultEncryptedIdsKey, encrypted);
    final hidden =
        prefs.getStringList(_vaultHiddenIdsKey)?.toList() ?? <String>[];
    hidden.remove(viewId);
    await prefs.setStringList(_vaultHiddenIdsKey, hidden);
  }

  Future<void> _applyRemoteAppearance({
    required SyncJournal j,
    required SharedPreferences prefs,
    required Map<String, String> localClocks,
    required SyncChangeRecord rec,
  }) async {
    final curTheme = prefs.getString(_customThemesKey) ?? '';
    final curAccent = prefs.getString(_curatedAccentKey) ?? '';
    final local = <String, dynamic>{
      'customThemes': curTheme,
      'curatedAccent': curAccent,
    };
    final outcome = SyncMergeEngine.mergePerField(
      local: local,
      localFieldClocks: localClocks,
      remote: rec.payload,
      remoteFieldClocks: rec.fieldHlc,
      fallbackRemoteHlc: rec.hlc,
    );
    await j.setFieldClocks(rec.compositeKey, outcome.updatedFieldClocks);
    if (outcome.changed) {
      if ((outcome.merged['customThemes'] ?? '').toString().isNotEmpty) {
        await prefs.setString(
          _customThemesKey,
          outcome.merged['customThemes'].toString(),
        );
      }
      if ((outcome.merged['curatedAccent'] ?? '').toString().isNotEmpty) {
        await prefs.setString(
          _curatedAccentKey,
          outcome.merged['curatedAccent'].toString(),
        );
      }
    }
    await _updateHashAfterMerge(j, rec, outcome.merged);
  }

  /// Scans all Notely Dart stores and queues changes into the durable Outbox.
  Future<void> _scanLocalStoresIntoOutbox(
    SyncJournal j,
    SharedPreferences prefs,
  ) async {
    await _scanMapList(j, prefs, _tasksKey, SyncItemType.task);
    await _scanMapList(j, prefs, _habitsKey, SyncItemType.habit);
    await _scanCounters(j, prefs);
    await _scanMapList(j, prefs, _projectsKey, SyncItemType.writingProject);
    await _scanMapList(j, prefs, _calendarEventsKey, SyncItemType.calendarEvent);
    await _scanMapList(j, prefs, _templatesKey, SyncItemType.userTemplate);
    await _scanMapList(j, prefs, _recordingsKey, SyncItemType.recordingManifest);
    await _scanSheets(j, prefs);
    await _scanSyncedBlocks(j, prefs);
    await _scanVaults(j, prefs);
    await _scanAppearance(j, prefs);
  }

  Future<void> _scanMapList(
    SyncJournal j,
    SharedPreferences prefs,
    String prefKey,
    SyncItemType type,
  ) async {
    final items = _decodeMapList(prefs.getString(prefKey));
    for (final item in items) {
      final id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;
      if (j.isTombstonedAt('${type.id}:$id', j.clock.current.encode())) {
        continue;
      }
      await j.enqueueLocalChange(
        itemId: id,
        itemType: type,
        op: SyncOp.upsert,
        payload: item,
      );
    }
  }

  Future<void> _scanCounters(SyncJournal j, SharedPreferences prefs) async {
    final items = _decodeMapList(prefs.getString(_countersKey));
    for (final item in items) {
      final id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;
      final normalized = Map<String, dynamic>.from(item);
      // Ensure baseline & PN-counter maps exist so offline +/- merges additively.
      final val = (normalized['value'] as num?)?.toInt() ?? 0;
      if (normalized['posByDevice'] == null &&
          normalized['negByDevice'] == null) {
        normalized['resetEpoch'] =
            (normalized['resetEpoch'] as num?)?.toInt() ?? 0;
        normalized['epochBaseline'] = 0;
        if (val >= 0) {
          normalized['posByDevice'] = {j.deviceId: val};
          normalized['negByDevice'] = <String, int>{};
        } else {
          normalized['posByDevice'] = <String, int>{};
          normalized['negByDevice'] = {j.deviceId: -val};
        }
      }
      await j.enqueueLocalChange(
        itemId: id,
        itemType: SyncItemType.counter,
        op: SyncOp.upsert,
        payload: normalized,
      );
    }
  }

  Future<void> _scanSheets(SyncJournal j, SharedPreferences prefs) async {
    final indexMap = _decodeSheetIndex(prefs.getString(_sheetsIndexKey));
    for (final entry in indexMap.entries) {
      await j.enqueueLocalChange(
        itemId: entry.key,
        itemType: SyncItemType.sheet,
        op: SyncOp.upsert,
        payload: entry.value,
      );
    }
  }

  Future<void> _scanSyncedBlocks(SyncJournal j, SharedPreferences prefs) async {
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_syncedBlockPrefix)) continue;
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = (jsonDecode(raw) as Map).cast<String, dynamic>();
        final syncId =
            (decoded['syncId'] ?? key.substring(_syncedBlockPrefix.length))
                .toString();
        if (syncId.isEmpty) continue;
        await j.enqueueLocalChange(
          itemId: syncId,
          itemType: SyncItemType.syncedBlock,
          op: SyncOp.upsert,
          payload: decoded,
        );
      } catch (_) {}
    }
  }

  Future<void> _scanVaults(SyncJournal j, SharedPreferences prefs) async {
    try {
      await SecurityVaultService.instance.reloadFromPrefs();
      final vaultPayload = await SecurityVaultService.instance
          .exportSyncedVaultState(dirOverride: vaultDirOverride);
      final views =
          (vaultPayload['views'] as Map?)?.cast<String, dynamic>() ?? const {};
      for (final entry in views.entries) {
        final viewId = entry.key;
        final data = (entry.value as Map).cast<String, dynamic>();
        await j.enqueueLocalChange(
          itemId: viewId,
          itemType: SyncItemType.securityVault,
          op: SyncOp.upsert,
          payload: data,
        );
      }
    } catch (_) {}
  }

  Future<void> _scanAppearance(SyncJournal j, SharedPreferences prefs) async {
    final themes = prefs.getString(_customThemesKey) ?? '';
    final accent = prefs.getString(_curatedAccentKey) ?? '';
    if (themes.isEmpty && accent.isEmpty) return;
    await j.enqueueLocalChange(
      itemId: 'workspace_appearance',
      itemType: SyncItemType.appearance,
      op: SyncOp.upsert,
      payload: {
        if (themes.isNotEmpty) 'customThemes': themes,
        if (accent.isNotEmpty) 'curatedAccent': accent,
      },
    );
  }

  Future<void> _refreshLiveStores(Set<SyncItemType> types) async {
    if (types.contains(SyncItemType.writingProject)) {
      await WritingProjectStore.instance.reloadFromPrefs();
    }
    if (types.contains(SyncItemType.task) ||
        types.contains(SyncItemType.habit) ||
        types.contains(SyncItemType.counter)) {
      await ProductivityStore.instance.reloadAllFromPrefs();
    }
    if (types.contains(SyncItemType.sheet)) {
      await NotelySheetRegistry.instance.reloadFromPrefs();
    }
    if (types.contains(SyncItemType.syncedBlock)) {
      await SyncedBlockStore.instance.reloadFromPrefs();
    }
    if (types.contains(SyncItemType.securityVault)) {
      await SecurityVaultService.instance.reloadFromPrefs();
    }
    if (types.contains(SyncItemType.calendarEvent)) {
      await CalendarMeetingsStore.loadEvents();
    }
  }

  Future<Map<String, int>> _computeLocalCountsByType(
    SharedPreferences prefs,
  ) async {
    return {
      SyncItemType.task.id: _decodeMapList(prefs.getString(_tasksKey)).length,
      SyncItemType.habit.id: _decodeMapList(prefs.getString(_habitsKey)).length,
      SyncItemType.counter.id:
          _decodeMapList(prefs.getString(_countersKey)).length,
      SyncItemType.writingProject.id:
          _decodeMapList(prefs.getString(_projectsKey)).length,
      SyncItemType.sheet.id:
          _decodeSheetIndex(prefs.getString(_sheetsIndexKey)).length,
      SyncItemType.calendarEvent.id:
          _decodeMapList(prefs.getString(_calendarEventsKey)).length,
      SyncItemType.userTemplate.id:
          _decodeMapList(prefs.getString(_templatesKey)).length,
    };
  }

  static Map<String, Map<String, dynamic>> _decodeSheetIndex(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final out = <String, Map<String, dynamic>>{};
        decoded.forEach((k, v) {
          if (k != null && v is Map) {
            out[k.toString()] = v.cast<String, dynamic>();
          }
        });
        return out;
      }
    } catch (_) {}
    return {};
  }

  Future<Map<String, Map<String, dynamic>>> _snapshotLocalItemsByKey(
    SharedPreferences prefs,
  ) async {
    final map = <String, Map<String, dynamic>>{};
    void addList(String prefKey, SyncItemType type) {
      for (final item in _decodeMapList(prefs.getString(prefKey))) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty) map['${type.id}:$id'] = item;
      }
    }

    addList(_tasksKey, SyncItemType.task);
    addList(_habitsKey, SyncItemType.habit);
    addList(_countersKey, SyncItemType.counter);
    addList(_projectsKey, SyncItemType.writingProject);
    addList(_calendarEventsKey, SyncItemType.calendarEvent);
    addList(_templatesKey, SyncItemType.userTemplate);
    return map;
  }

  /// Daily / startup reconciliation verifying local item counts match the
  /// cloud watermark; repairs divergence cleanly by forcing re-scan & cursor catchup.
  Future<SyncReconcileReport> reconcile({
    required SyncCloudTransport transport,
    required String uid,
    required String idToken,
    SyncHeadMetadata? remoteHead,
    SharedPreferences? prefs,
  }) async {
    final j = _journal!;
    final pInst = prefs ?? prefsOverride ?? await SharedPreferences.getInstance();
    final localCounts = await _computeLocalCountsByType(pInst);
    final head = remoteHead ??
        await transport.fetchHead(uid: uid, idToken: idToken) ??
        const SyncHeadMetadata();
    final remoteCounts = head.countsByType;

    var matched = true;
    var requeued = 0;
    var refetched = 0;

    for (final entry in localCounts.entries) {
      final rCount = remoteCounts[entry.key] ?? 0;
      if (entry.value > rCount) {
        matched = false;
        requeued += entry.value - rCount;
      } else if (rCount > entry.value) {
        matched = false;
        refetched += rCount - entry.value;
      }
    }

    if (!matched && refetched > 0) {
      j.bootstrapComplete = false;
      final touched = <SyncItemType>{};
      await _pullPagesAndApply(
        j: j,
        prefs: pInst,
        transport: transport,
        uid: uid,
        idToken: idToken,
        remoteHead: head,
        touchedTypes: touched,
      );
      if (touched.isNotEmpty) {
        await _refreshLiveStores(touched);
      }
    }

    j.lastReconcileMs = DateTime.now().millisecondsSinceEpoch;
    await j.saveState();
    return SyncReconcileReport(
      timestampMs: j.lastReconcileMs,
      matched: matched,
      requeuedUploads: requeued,
      refetchedRemote: refetched,
      localCounts: localCounts,
      remoteCounts: remoteCounts,
    );
  }

  Future<void> resolveConflictKeepLocal(String conflictId) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    await j.resolveConflict(conflictId, resolution: 'keep_local');
    _publishJournalNotifiers();
  }

  Future<void> resolveConflictKeepRemote(String conflictId) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    final c = j.conflicts.firstWhere(
      (x) => x.conflictId == conflictId,
      orElse: () => ConflictCopyRecord(
        conflictId: '',
        itemId: '',
        itemType: SyncItemType.document,
        title: '',
        localDeviceId: '',
        remoteDeviceId: '',
        localHlc: '',
        remoteHlc: '',
        localSummary: '',
        remoteSummary: '',
        localPayload: const {},
        remotePayload: const {},
        createdAtMs: 0,
      ),
    );
    if (c.conflictId.isEmpty) return;

    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    await _applyRemoteUpsert(
      j: j,
      prefs: prefs,
      rec: SyncChangeRecord(
        changeId: 'resolve_${c.conflictId}',
        itemId: c.itemId.split('/').first,
        itemType: c.itemType,
        op: SyncOp.upsert,
        hlc: j.clock.tick().encode(),
        deviceId: c.remoteDeviceId,
        payload: c.remotePayload,
      ),
    );
    await _refreshLiveStores({c.itemType});
    await j.resolveConflict(conflictId, resolution: 'keep_remote');
    _publishJournalNotifiers();
  }

  Future<void> resolveConflictKeepBoth(String conflictId) async {
    final j = await _ensureInitialized();
    if (j == null) return;
    final c = j.conflicts.firstWhere(
      (x) => x.conflictId == conflictId,
      orElse: () => ConflictCopyRecord(
        conflictId: '',
        itemId: '',
        itemType: SyncItemType.document,
        title: '',
        localDeviceId: '',
        remoteDeviceId: '',
        localHlc: '',
        remoteHlc: '',
        localSummary: '',
        remoteSummary: '',
        localPayload: const {},
        remotePayload: const {},
        createdAtMs: 0,
      ),
    );
    if (c.conflictId.isEmpty) return;
    if (c.itemType == SyncItemType.sheet) {
      final prefs = prefsOverride ?? await SharedPreferences.getInstance();
      final copyId = '${c.itemId}_conflict_${c.createdAtMs}';
      final copyMap = Map<String, dynamic>.from(c.remotePayload)
        ..['id'] = copyId
        ..['title'] = '${c.title} (Conflict Copy)';
      final indexMap = _decodeSheetIndex(prefs.getString(_sheetsIndexKey));
      indexMap[copyId] = copyMap;
      await prefs.setString(_sheetsIndexKey, jsonEncode(indexMap));
      await _refreshLiveStores({SyncItemType.sheet});
    }
    await j.resolveConflict(conflictId, resolution: 'keep_both');
    _publishJournalNotifiers();
  }

  Future<void> removeDevice(String deviceId) async {
    final j = await _ensureInitialized();
    final session = await _readAuthSession();
    if (j == null || session == null) return;
    await _resolveTransport().removeDevice(
      uid: session.uid,
      idToken: session.idToken,
      deviceId: deviceId,
    );
    final remaining =
        j.devices.values.where((d) => d.deviceId != deviceId).toList();
    await j.updateDeviceRegistry(remaining);
    _publishJournalNotifiers();
  }

  /// Creates an automatic backup, resets local sync cursors, and performs a
  /// clean re-pull from the cloud change feed.
  Future<SyncStatusSnapshot> resetAndResyncFromCloud() async {
    final j = await _ensureInitialized();
    if (j == null) return statusNotifier.value;
    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    await j.ensurePreSyncBackup(
      force: true,
      prefsOverride: prefs,
      vaultDirOverride: vaultDirOverride,
    );
    await j.resetCursorAndCachesForResync();
    return syncNow(skipHeadCheck: true, runReconcile: true);
  }

  static List<Map<String, dynamic>> _decodeMapList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static String _maxHlcString(String a, String b) {
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    return HlcTimestamp.parseOrZero(a) >= HlcTimestamp.parseOrZero(b) ? a : b;
  }
}
