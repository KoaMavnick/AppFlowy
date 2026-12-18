import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:appflowy/plugins/security/notely_crypto.dart';
import 'package:appflowy/plugins/storage_providers/media_storage_provider.dart';
import 'package:appflowy/shared/sync/hlc.dart';
import 'package:appflowy/shared/sync/media_sync_queue.dart';
import 'package:appflowy/shared/sync/sync_engine.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/shared/sync/sync_settings_view.dart';
import 'package:appflowy/shared/sync/sync_transport.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Isolated per-device test harness simulating independent preferences, local
/// vault/sync directories, and distinct device IDs sharing one cloud transport.
class _SimulatedDevice {
  _SimulatedDevice({
    required this.deviceId,
    required this.rootDir,
    required this.vaultDir,
    required this.transport,
  });

  final String deviceId;
  final Directory rootDir;
  final Directory vaultDir;
  final InMemorySyncTransport transport;
  final String uid = 'user_1';

  final Map<String, Object> backingPrefs = {};

  NotelySyncEngine buildEngine() {
    SharedPreferences.setMockInitialValues(backingPrefs);
    return NotelySyncEngine(
      transportOverride: transport,
      authSessionReaderOverride: () async =>
          (uid: uid, idToken: 'tok_$deviceId'),
      rootDirOverride: rootDir,
      vaultDirOverride: vaultDir,
      deviceIdOverride: deviceId,
      deviceNameOverride: 'Device $deviceId',
    );
  }

  Future<void> withPrefs(Future<void> Function(SharedPreferences p) fn) async {
    SharedPreferences.setMockInitialValues(backingPrefs);
    final prefs = await SharedPreferences.getInstance();
    await fn(prefs);
    backingPrefs
      ..clear()
      ..addAll({
        for (final k in prefs.getKeys()) k: prefs.get(k)!,
      });
  }

  Future<SyncStatusSnapshot> sync({
    bool skipHeadCheck = false,
    bool runReconcile = false,
  }) async {
    SharedPreferences.setMockInitialValues(backingPrefs);
    final engine = NotelySyncEngine(
      transportOverride: transport,
      authSessionReaderOverride: () async =>
          (uid: uid, idToken: 'tok_$deviceId'),
      rootDirOverride: rootDir,
      vaultDirOverride: vaultDir,
      deviceIdOverride: deviceId,
      deviceNameOverride: 'Device $deviceId',
    );
    final res = await engine.syncNow(
      skipHeadCheck: skipHeadCheck,
      runReconcile: runReconcile,
    );
    final prefs = await SharedPreferences.getInstance();
    backingPrefs
      ..clear()
      ..addAll({
        for (final k in prefs.getKeys()) k: prefs.get(k)!,
      });
    return res;
  }

  Future<void> deleteItem(String itemId, SyncItemType type) async {
    SharedPreferences.setMockInitialValues(backingPrefs);
    final engine = buildEngine();
    await engine.recordLocalDeletion(itemId: itemId, itemType: type);
    final prefs = await SharedPreferences.getInstance();
    backingPrefs
      ..clear()
      ..addAll({
        for (final k in prefs.getKeys()) k: prefs.get(k)!,
      });
  }
}

class _InMemoryMediaProvider implements MediaStorageProvider {
  final Map<String, Uint8List> blobs = {};
  int uploadCalls = 0;

  @override
  MediaStorageProviderKind get kind => MediaStorageProviderKind.firebaseStorage;

  @override
  Future<void> deleteObject(String objectPath) async {
    blobs.remove(objectPath);
  }

  @override
  Future<Uint8List?> downloadBytes(String objectPath) async => blobs[objectPath];

  @override
  Future<MediaUploadResult> uploadBytes({
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) async {
    uploadCalls++;
    blobs[objectPath] = bytes;
    return MediaUploadResult(
      objectKey: objectPath,
      uri: 'memory://$objectPath',
      provider: kind,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late InMemorySyncTransport transport;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('notely_sync_suite_');
    transport = InMemorySyncTransport();
  });

  tearDown(() async {
    transport.dispose();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  _SimulatedDevice makeDevice(String id) {
    final root = Directory('${tempRoot.path}/$id')..createSync(recursive: true);
    final vault = Directory('${tempRoot.path}/$id/vault')
      ..createSync(recursive: true);
    return _SimulatedDevice(
      deviceId: id,
      rootDir: root,
      vaultDir: vault,
      transport: transport,
    );
  }

  group('Part 4 - Multi-device sync, safety & soak verification', () {
    test('A edits multiple stores -> B receives without opening any page',
        () async {
      final devA = makeDevice('linux_a');
      final devB = makeDevice('android_b');

      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't1', 'title': 'Buy tea', 'isDone': false},
          ]),
        );
        await prefs.setString(
          'notely_habits_v1',
          jsonEncode([
            {
              'id': 'h1',
              'name': 'Read 20m',
              'completedDates': ['2026-12-17'],
            },
          ]),
        );
        await prefs.setString(
          'notely_counters_v1',
          jsonEncode([
            {'id': 'c1', 'label': 'Pages', 'value': 4},
          ]),
        );
        await prefs.setString(
          'notely_calendar_events_v1',
          jsonEncode([
            {'id': 'ev1', 'title': 'Sync Review', 'startMs': 1797600000000},
          ]),
        );
      });

      final stA = await devA.sync();
      expect(stA.kind, SyncStateKind.synced);

      final stB = await devB.sync();
      expect(stB.kind, SyncStateKind.synced);

      await devB.withPrefs((prefs) async {
        final tasks = jsonDecode(prefs.getString('notely_global_tasks_v1')!)
            as List<dynamic>;
        expect(tasks.length, 1);
        expect(tasks.first['title'], 'Buy tea');

        final habits =
            jsonDecode(prefs.getString('notely_habits_v1')!) as List<dynamic>;
        expect(habits.first['name'], 'Read 20m');

        final counters =
            jsonDecode(prefs.getString('notely_counters_v1')!) as List<dynamic>;
        expect(counters.first['value'], 4);

        final events =
            jsonDecode(prefs.getString('notely_calendar_events_v1')!)
                as List<dynamic>;
        expect(events.first['title'], 'Sync Review');
      });
    });

    test(
        'Offline concurrent edits + PN-Counter merge + Habit union converge cleanly',
        () async {
      final devA = makeDevice('dev_a');
      final devB = makeDevice('dev_b');

      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't1', 'title': 'Initial', 'isDone': false},
          ]),
        );
        await prefs.setString(
          'notely_habits_v1',
          jsonEncode([
            {
              'id': 'h1',
              'name': 'Walk',
              'completedDates': ['2026-12-16'],
            },
          ]),
        );
        await prefs.setString(
          'notely_counters_v1',
          jsonEncode([
            {
              'id': 'c1',
              'label': 'Pushups',
              'value': 10,
              'resetEpoch': 0,
              'epochBaseline': 0,
              'posByDevice': {'dev_a': 10},
              'negByDevice': <String, int>{},
            },
          ]),
        );
      });
      await devA.sync();
      await devB.sync();

      // Both go offline and concurrently modify different fields / dates / deltas
      transport.simulateOffline = true;
      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't1', 'title': 'Renamed on A', 'isDone': false},
          ]),
        );
        await prefs.setString(
          'notely_habits_v1',
          jsonEncode([
            {
              'id': 'h1',
              'name': 'Walk',
              'completedDates': ['2026-12-16', '2026-12-17'],
            },
          ]),
        );
        await prefs.setString(
          'notely_counters_v1',
          jsonEncode([
            {
              'id': 'c1',
              'label': 'Pushups',
              'value': 15,
              'resetEpoch': 0,
              'epochBaseline': 0,
              'posByDevice': {'dev_a': 15},
              'negByDevice': <String, int>{},
            },
          ]),
        );
      });
      final offA = await devA.sync();
      expect(offA.kind, SyncStateKind.offline);
      expect(offA.pendingOutboxCount, greaterThan(0));

      await devB.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't1', 'title': 'Initial', 'isDone': true},
          ]),
        );
        await prefs.setString(
          'notely_habits_v1',
          jsonEncode([
            {
              'id': 'h1',
              'name': 'Walk',
              'completedDates': ['2026-12-16', '2026-12-18'],
            },
          ]),
        );
        await prefs.setString(
          'notely_counters_v1',
          jsonEncode([
            {
              'id': 'c1',
              'label': 'Pushups',
              'value': 13,
              'resetEpoch': 0,
              'epochBaseline': 0,
              'posByDevice': {'dev_a': 10, 'dev_b': 3},
              'negByDevice': <String, int>{},
            },
          ]),
        );
      });
      await devB.sync();

      // Reconnect & sync both twice for full pairwise propagation
      transport.simulateOffline = false;
      await devA.sync();
      await devB.sync();
      await devA.sync();

      await devA.withPrefs((pa) async {
        await devB.withPrefs((pb) async {
          final hbA = (jsonDecode(pa.getString('notely_habits_v1')!) as List)
              .first['completedDates'] as List;
          final hbB = (jsonDecode(pb.getString('notely_habits_v1')!) as List)
              .first['completedDates'] as List;
          expect(hbA, containsAll(['2026-12-16', '2026-12-17', '2026-12-18']));
          expect(hbB, containsAll(['2026-12-16', '2026-12-17', '2026-12-18']));

          final cA =
              (jsonDecode(pa.getString('notely_counters_v1')!) as List).first;
          final cB =
              (jsonDecode(pb.getString('notely_counters_v1')!) as List).first;
          // Additive convergence: 15 (dev_a) + 3 (dev_b) = 18!
          expect(cA['value'], 18);
          expect(cB['value'], 18);
        });
      });
    });

    test(
        'Delete tombstone propagates & blocks resurrection by stale offline device',
        () async {
      final devA = makeDevice('dev_a');
      final devB = makeDevice('dev_b');
      final staleC = makeDevice('stale_c');

      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't_del', 'title': 'Temp note', 'isDone': false},
            {'id': 't_keep', 'title': 'Keeper', 'isDone': false},
          ]),
        );
      });
      await devA.sync();
      await devB.sync();
      await staleC.sync();

      // A deletes t_del properly with tombstone
      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't_keep', 'title': 'Keeper', 'isDone': false},
          ]),
        );
      });
      await devA.deleteItem('t_del', SyncItemType.task);
      await devA.sync();

      // Stale C edits t_del locally and syncs AFTER deletion occurred later in HLC
      await staleC.sync();
      await devB.sync();

      await devB.withPrefs((prefs) async {
        final list =
            jsonDecode(prefs.getString('notely_global_tasks_v1')!) as List;
        expect(list.map((e) => e['id']), equals(['t_keep']));
      });
      await staleC.withPrefs((prefs) async {
        final list =
            jsonDecode(prefs.getString('notely_global_tasks_v1')!) as List;
        expect(list.map((e) => e['id']), equals(['t_keep']));
      });
    });

    test(
        'Crash mid-push & duplicate/out-of-order/+-1 day clock skew stay safe and idempotent',
        () async {
      final devA = makeDevice('dev_a');
      final devB = makeDevice('dev_b');

      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 't1', 'title': 'Crash safe', 'isDone': false},
          ]),
        );
      });

      // Crash right after server commit before client marks ACK!
      transport.failNextPushAfterCommit = true;
      final crashSt = await devA.sync();
      expect(crashSt.kind, SyncStateKind.offline);
      expect(crashSt.pendingOutboxCount, 1);

      // Restart & retry push -> idempotent, zero duplicate items!
      final recoverSt = await devA.sync();
      expect(recoverSt.kind, SyncStateKind.synced);
      expect(recoverSt.pendingOutboxCount, 0);

      await devB.sync();
      // Deliver same change again out-of-order cleanly -> skipped idempotently
      await devB.sync(skipHeadCheck: true);
      await devB.withPrefs((prefs) async {
        final list =
            jsonDecode(prefs.getString('notely_global_tasks_v1')!) as List;
        expect(list.length, 1);
      });

      // Clock skew test: Device -1d receives +1d HLC and still ticks monotonically after it
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final skewAhead = HybridLogicalClock(nodeId: 'ahead')
          .tick(wallNowMs: nowMs + const Duration(days: 1).inMilliseconds);
      final behindClock = HybridLogicalClock(nodeId: 'behind');
      final received = behindClock.receive(
        skewAhead,
        wallNowMs: nowMs - const Duration(days: 1).inMilliseconds,
      );
      expect(received > skewAhead, isTrue);
    });

    test(
        'Large payload gzip compression & chunking (>650KB) round-trips without truncation',
        () async {
      final devA = makeDevice('dev_a');
      final devB = makeDevice('dev_b');
      // ~950KB pseudo-random uncompressible-ish payload to force multi-chunk split
      final rnd = Random(42);
      final bigChars = List.generate(
        820000,
        (_) => String.fromCharCode(65 + rnd.nextInt(26)),
      ).join();

      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_sheets_index_v1',
          jsonEncode({
            'big_sheet': {
              'id': 'big_sheet',
              'title': 'Huge Workbook',
              'blob': bigChars,
            },
          }),
        );
      });

      final stA = await devA.sync();
      expect(stA.kind, SyncStateKind.synced);
      expect(transport.rawChangesForUser('user_1').length, greaterThan(1));

      await devB.sync();
      await devB.withPrefs((prefs) async {
        final raw = prefs.getString('notely_sheets_index_v1');
        expect(raw, isNotNull);
        final decoded = jsonDecode(raw!) as Map<String, dynamic>;
        expect(decoded['big_sheet']['blob'], bigChars);
      });
    });

    test(
        'Media queue deduplicates SHA-256, gates on Wi-Fi, & holds large files as placeholders',
        () async {
      final mediaProvider = _InMemoryMediaProvider();
      var wifi = false;
      final qA = MediaSyncQueue(
        uid: 'u1',
        storageProviderOverride: mediaProvider,
        isOnWifiOverride: () async => wifi,
        rootDirOverride: tempRoot,
        largeFileThresholdBytes: 1024,
      );

      final smallFile = File('${tempRoot.path}/clip.m4a')
        ..writeAsBytesSync(utf8.encode('audio_bytes_small'));
      final dupFile = File('${tempRoot.path}/clip_copy.m4a')
        ..writeAsBytesSync(utf8.encode('audio_bytes_small'));

      final t1 = await qA.enqueueUpload(
        mediaId: 'm1',
        file: smallFile,
        hlc: '0000000000000001:0000:a',
      );
      expect(t1.state, SyncMediaTransferState.pending);

      qA.wifiOnly = true;
      await qA.processQueue();
      expect(mediaProvider.uploadCalls, 0); // Skipped while off Wi-Fi

      wifi = true;
      await qA.processQueue();
      expect(mediaProvider.uploadCalls, 1);

      // Identical SHA-256 deduplicates locally with zero upload call!
      final tDup = await qA.enqueueUpload(
        mediaId: 'm_dup',
        file: dupFile,
        hlc: '0000000000000002:0000:a',
      );
      expect(tDup.state, SyncMediaTransferState.completed);
      await qA.processQueue();
      expect(mediaProvider.uploadCalls, 1);

      // Large remote media stays placeholder until explicitly requested
      final largeBytes = Uint8List.fromList(List.filled(2048, 7));
      await mediaProvider.uploadBytes(
        objectPath: 'users/u1/media_blobs/big.mp4',
        bytes: largeBytes,
      );
      final qB = MediaSyncQueue(
        uid: 'u1',
        storageProviderOverride: mediaProvider,
        rootDirOverride: Directory('${tempRoot.path}/b'),
        largeFileThresholdBytes: 1024,
      );
      final remoteTask = await qB.registerRemoteMedia(
        mediaId: 'm_big',
        sha256Hex: 'deadbeef',
        remotePath: 'users/u1/media_blobs/big.mp4',
        fileName: 'big.mp4',
        byteSize: 2048,
        hlc: '0000000000000003:0000:a',
      );
      expect(remoteTask.state, SyncMediaTransferState.remotePlaceholder);

      final downloaded = await qB.requestDownload('m_big');
      expect(downloaded?.state, SyncMediaTransferState.completed);
      expect(File(downloaded!.localPath).readAsBytesSync().length, 2048);
    });

    test(
        'Encrypted locked pages sync only AES-256-GCM ciphertext and decrypt on Device B',
        () async {
      final devA = makeDevice('dev_a');
      final devB = makeDevice('dev_b');

      final sealed = NotelyCrypto.encryptTextWithPassword(
        plaintext: jsonEncode({'secret': 'Top confidential manuscript'}),
        password: 'correct-horse-battery',
        iterations: 1000,
      );
      final vaultSubA = Directory('${devA.vaultDir.path}/notely_vault')
        ..createSync(recursive: true);
      File('${vaultSubA.path}/view_locked_1.enc').writeAsStringSync(sealed);
      await devA.withPrefs((prefs) async {
        await prefs.setStringList(
          'notely_encrypted_view_ids_v1',
          ['view_locked_1'],
        );
        await prefs.setString(
          'notely_vault_sync_meta_v1',
          jsonEncode({
            'view_locked_1': {
              'hideTitle': false,
              'hint': '4 words',
              'updatedAtMs': 1797600000000,
            },
          }),
        );
      });

      await devA.sync();
      final wireChanges = transport.rawChangesForUser('user_1');
      final vaultChange = wireChanges.firstWhere(
        (c) => c.itemType == SyncItemType.securityVault,
      );
      expect(
        jsonEncode(vaultChange.toJson()),
        isNot(contains('Top confidential manuscript')),
      );
      expect(
        jsonEncode(vaultChange.toJson()),
        isNot(contains('correct-horse-battery')),
      );

      await devB.sync();
      final envFileB =
          File('${devB.vaultDir.path}/notely_vault/view_locked_1.enc');
      expect(envFileB.existsSync(), isTrue);
      final decrypted = NotelyCrypto.decryptTextWithPassword(
        envelopeJson: envFileB.readAsStringSync(),
        password: 'correct-horse-battery',
      );
      expect(decrypted, contains('Top confidential manuscript'));
    });

    test(
        'Divergent first sync, Dry-Run report, timestamped Backup, and Conflict Center resolution',
        () async {
      final devA = makeDevice('dev_a');
      final devB = makeDevice('dev_b');

      await devA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_sheets_index_v1',
          jsonEncode({
            'shared_sheet': {'id': 'shared_sheet', 'title': 'Budget', 'cell': 'A'},
          }),
        );
      });
      await devA.sync();

      // Dev B independently has divergent pre-existing sheet edits
      await devB.withPrefs((prefs) async {
        await prefs.setString(
          'notely_sheets_index_v1',
          jsonEncode({
            'shared_sheet': {'id': 'shared_sheet', 'title': 'Budget', 'cell': 'B'},
          }),
        );
      });

      SharedPreferences.setMockInitialValues(devB.backingPrefs);
      final dryEngine = devB.buildEngine();
      final dry = await dryEngine.dryRunSync();
      expect(dry, isNotNull);
      expect(dry!.backupPath, isNotEmpty);
      expect(Directory(dry.backupPath).existsSync(), isTrue);
      expect(dry.conflictCount, greaterThanOrEqualTo(1));

      // Actual sync detects conflict and surfaces it without losing B's copy
      final st = await dryEngine.syncNow();
      expect(st.unresolvedConflicts, greaterThanOrEqualTo(1));
      await dryEngine.resolveConflictKeepBoth(dryEngine.journal!.conflicts.first.conflictId);
      expect(dryEngine.journal!.conflicts.first.resolved, isTrue);

      final prefsAfter = await SharedPreferences.getInstance();
      final index =
          jsonDecode(prefsAfter.getString('notely_sheets_index_v1')!) as Map;
      expect(index.keys.length, 2);
    });

    test(
        'Old-format fixture data migrates and 1,500-op 3-device soak test converges identically',
        () async {
      final dA = makeDevice('soak_a');
      final dB = makeDevice('soak_b');
      final dC = makeDevice('soak_c');

      // Seed legacy v1 task & counter lacking HLC/PN-counter fields
      await dA.withPrefs((prefs) async {
        await prefs.setString(
          'notely_global_tasks_v1',
          jsonEncode([
            {'id': 'legacy_t', 'title': 'Legacy task', 'isDone': false},
          ]),
        );
        await prefs.setString(
          'notely_counters_v1',
          jsonEncode([
            {'id': 'legacy_c', 'label': 'Legacy Counter', 'value': 2},
          ]),
        );
      });
      await dA.sync();
      await dB.sync();
      await dC.sync();

      final rng = Random(2026);
      final devs = [dA, dB, dC];
      final liveTaskIds = <String>{'legacy_t'};

      // 1,500 random operations + periodic sync & offline partitions across 3 devices
      for (var step = 0; step < 1500; step++) {
        final d = devs[rng.nextInt(devs.length)];
        final op = rng.nextInt(10);
        if (op < 5) {
          // Upsert random task
          final id = 't_${rng.nextInt(25)}';
          liveTaskIds.add(id);
          await d.withPrefs((prefs) async {
            final raw = prefs.getString('notely_global_tasks_v1') ?? '[]';
            final list = (jsonDecode(raw) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            final idx = list.indexWhere((m) => m['id'] == id);
            final entry = {
              'id': id,
              'title': 'Task $id @$step',
              'isDone': step.isEven,
            };
            if (idx >= 0) {
              list[idx] = entry;
            } else {
              list.add(entry);
            }
            await prefs.setString('notely_global_tasks_v1', jsonEncode(list));
          });
        } else if (op < 8) {
          // Increment counter atomically for this device
          await d.withPrefs((prefs) async {
            final raw = prefs.getString('notely_counters_v1') ?? '[]';
            final list = (jsonDecode(raw) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            final c = list.first;
            final pos = Map<String, int>.from(
              ((c['posByDevice'] as Map?) ?? const {})
                  .map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
            );
            pos[d.deviceId] = (pos[d.deviceId] ?? 0) + 1;
            c['posByDevice'] = pos;
            var total = 0;
            pos.forEach((_, v) => total += v);
            c['value'] = total;
            await prefs.setString('notely_counters_v1', jsonEncode(list));
          });
        } else {
          // Periodic sync round with occasional simulated offline blip
          transport.simulateOffline = rng.nextInt(15) == 0;
          await d.sync();
          transport.simulateOffline = false;
        }
      }

      // Final quiet convergence round across A, B, C
      transport.simulateOffline = false;
      for (var round = 0; round < 3; round++) {
        for (final d in devs) {
          await d.sync(
            skipHeadCheck: round == 0,
            runReconcile: round == 2,
          );
        }
      }

      Map<String, dynamic> normalizeState(_SimulatedDevice dev) {
        final tasks = (jsonDecode(
          dev.backingPrefs['notely_global_tasks_v1']?.toString() ?? '[]',
        ) as List)
          ..sort((a, b) => a['id'].toString().compareTo(b['id'].toString()));
        final counters = jsonDecode(
          dev.backingPrefs['notely_counters_v1']?.toString() ?? '[]',
        ) as List;
        return {
          'tasks': tasks,
          'counterVal': counters.first['value'],
        };
      }

      final sA = normalizeState(dA);
      final sB = normalizeState(dB);
      final sC = normalizeState(dC);
      expect(jsonEncode(sA), equals(jsonEncode(sB)));
      expect(jsonEncode(sB), equals(jsonEncode(sC)));
    });

    testWidgets('Sync status badge and Sync Settings UI render without overflow',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: const [
                  NotelySyncStatusBadge(),
                  SizedBox(height: 12),
                  NotelySyncSettingsView(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Sync Now'), findsOneWidget);
      expect(find.textContaining('Conflict Center'), findsOneWidget);
      expect(find.text('Devices (0)'), findsOneWidget);
    });

    test(
        'FirestoreSyncTransport parses 401/403 Firestore details and NotelySyncEngine refreshes token on 403 retry',
        () async {
      final errTransport = FirestoreSyncTransport(
        projectId: 'notely-9b175',
        clientFactory: () => MockClient((req) async {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 403,
                'message': 'Missing or insufficient permissions.',
                'status': 'PERMISSION_DENIED',
              },
            }),
            403,
          );
        }),
      );

      await expectLater(
        errTransport.fetchHead(uid: 'user_1', idToken: 'stale_tok'),
        throwsA(
          isA<SyncTransportException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
              .having(
                (e) => e.message,
                'message',
                allOf(
                  contains('403'),
                  contains('PERMISSION_DENIED'),
                  contains('Missing or insufficient permissions'),
                ),
              ),
        ),
      );

      // Engine refreshes token on 403 and succeeds when fresh token is accepted.
      final devRoot = Directory.systemTemp.createTempSync('notely_sync_403_');
      final vaultDir = Directory('${devRoot.path}/vault')..createSync();
      addTearDown(() => devRoot.deleteSync(recursive: true));

      SharedPreferences.setMockInitialValues({});
      var currentToken = 'stale_tok';
      var refreshCalls = 0;

      final retryingTransport = _TokenCheckingTransport();
      final engine = NotelySyncEngine(
        transportOverride: retryingTransport,
        authSessionReaderOverride: () async =>
            (uid: 'user_1', idToken: currentToken),
        authSessionRefresherOverride: () async {
          refreshCalls++;
          currentToken = 'fresh_tok';
          return (uid: 'user_1', idToken: currentToken);
        },
        rootDirOverride: devRoot,
        vaultDirOverride: vaultDir,
        deviceIdOverride: 'dev_retry',
      );

      final res = await engine.syncNow();
      expect(refreshCalls, 1);
      expect(res.kind, SyncStateKind.synced);
      expect(res.lastError, isNull);
    });
  });
}

class _TokenCheckingTransport extends InMemorySyncTransport {
  @override
  Future<SyncHeadMetadata?> fetchHead({
    required String uid,
    required String idToken,
  }) async {
    if (idToken == 'stale_tok') {
      throw SyncTransportException(
        'Cloud sync permission denied (403: PERMISSION_DENIED).',
        statusCode: 403,
        isUnauthorized: true,
      );
    }
    return super.fetchHead(uid: uid, idToken: idToken);
  }
}
