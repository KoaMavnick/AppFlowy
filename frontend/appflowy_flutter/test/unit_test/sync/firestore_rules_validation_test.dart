import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String findRepoRoot() {
    var dir = Directory.current;
    for (var i = 0; i < 6; i++) {
      if (File('${dir.path}/firestore.rules').existsSync()) {
        return dir.path;
      }
      dir = dir.parent;
    }
    return Directory.current.path;
  }

  group('Firebase Security Rules invariants (Item 13)', () {
    test('firestore.rules scopes every user collection and bounds payload sizes',
        () {
      final root = findRepoRoot();
      final rulesFile = File('$root/firestore.rules');
      expect(rulesFile.existsSync(), isTrue);
      final rules = rulesFile.readAsStringSync();

      // Default deny and no wide-open wildcards.
      expect(rules, contains("rules_version = '2';"));
      expect(rules, contains('allow read, write: if false;'));
      expect(rules, isNot(contains('allow read, write: if true')));

      // Per-user isolation across v2 sync collections and legacy CRDT collabs.
      for (final matchPath in [
        'match /users/{userId}',
        'match /collabs/{collabId}',
        'match /updates/{updateId}',
        'match /sync_changes/{changeId}',
        'match /sync_meta/{metaDoc}',
        'match /devices/{deviceId}',
        'match /media_index/{hash}',
      ]) {
        expect(rules, contains(matchPath));
      }

      expect(rules, contains('isApprovedUser(userId)'));
      expect(rules, contains('isValidSyncChange'));
      expect(rules, contains('isValidSyncMeta'));
      expect(rules, contains('isValidDevice'));
      expect(rules, contains('isValidMediaIndex'));

      // Payload bounds <= 900KB (Firestore 1 MiB safety headroom) & immutability.
      expect(rules, contains('921600'));
      expect(rules, contains("areImmutableFieldsUnchanged(['changeId'])"));
      expect(rules, contains("areImmutableFieldsUnchanged(['deviceId'])"));
      expect(rules, contains("areImmutableFieldsUnchanged(['sha256'])"));
    });

    test('storage.rules isolates media_blobs & recordings by owner UID <= 50MB',
        () {
      final root = findRepoRoot();
      final storageFile = File('$root/storage.rules');
      expect(storageFile.existsSync(), isTrue);
      final rules = storageFile.readAsStringSync();

      expect(rules, contains('match /users/{userId}/media_blobs/{fileName}'));
      expect(rules, contains('match /users/{userId}/recordings/{allPaths=**}'));
      expect(rules, contains('request.auth.uid == userId'));
      expect(rules, contains('50 * 1024 * 1024'));
      expect(rules, contains('allow read, write: if false;'));
    });

    test('firebase.json registers firestore and storage rules cleanly', () {
      final root = findRepoRoot();
      final fbJson = File('$root/firebase.json');
      expect(fbJson.existsSync(), isTrue);
      final content = fbJson.readAsStringSync();
      expect(content, contains('"rules": "firestore.rules"'));
      expect(content, contains('"indexes": "firestore.indexes.json"'));
      expect(content, contains('"rules": "storage.rules"'));
    });
  });
}
