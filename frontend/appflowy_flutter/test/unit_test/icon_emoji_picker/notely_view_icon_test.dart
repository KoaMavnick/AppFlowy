import 'dart:convert';
import 'dart:io';

import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/shared/icon_emoji_picker/icon.dart' as icon_model;
import 'package:appflowy/shared/icon_emoji_picker/icon_picker.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleJsonIcon =
      '{"groupName":"interface_essential","iconName":"dashboard-3","color":"0xFFFFBA00"}';

  setUpAll(() {
    kIconGroups = [
      icon_model.IconGroup(
        name: 'interface_essential',
        icons: [
          icon_model.Icon(
            name: 'dashboard-3',
            keywords: ['dashboard'],
            content:
                '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="6"/></svg>',
          ),
        ],
      ),
    ];
  });

  group('NotelyViewIconHelper', () {
    test('parses serialized groupName JSON as FlowyIconType.icon, never emoji',
        () {
      final parsed = NotelyViewIconHelper.parseRawIcon(sampleJsonIcon);
      expect(parsed.type, FlowyIconType.icon);
      expect(parsed.emoji, sampleJsonIcon);
      expect(NotelyViewIconHelper.editableIconString(sampleJsonIcon), '');
    });

    test('splits merged {"groupName":...} + page title cleanly', () {
      final merged = '$sampleJsonIcon Product Roadmap';
      final result = NotelyViewIconHelper.extractIconAndTitle(merged);
      expect(result.wasMerged, isTrue);
      expect(result.title, 'Product Roadmap');
      expect(result.icon.type, FlowyIconType.icon);
      expect(result.icon.emoji, sampleJsonIcon);
    });

    test('keeps normal emojis and clean titles untouched', () {
      final result = NotelyViewIconHelper.extractIconAndTitle(
        'Chapter 1: Dawn',
        existingIcon: '📖',
        existingIconType: ViewIconTypePB.Emoji,
      );
      expect(result.wasMerged, isFalse);
      expect(result.title, 'Chapter 1: Dawn');
      expect(result.icon.type, FlowyIconType.emoji);
      expect(result.icon.emoji, '📖');
    });

    test('sanitizeTitleOnly strips leaked JSON and falls back to Untitled', () {
      expect(NotelyViewIconHelper.sanitizeTitleOnly(sampleJsonIcon), 'Untitled');
      expect(
        NotelyViewIconHelper.sanitizeTitleOnly('$sampleJsonIcon - Design Doc'),
        'Design Doc',
      );
    });
  });

  group('NotelyViewIcon widget', () {
    testWidgets(
      'does not render raw groupName JSON text for ViewPB with Icon or merged name',
      (tester) async {
        final view = ViewPB()
          ..id = 'view-1'
          ..name = '$sampleJsonIcon Sprint Hub'
          ..layout = ViewLayoutPB.Document
          ..icon = (ViewIconPB()
            ..ty = ViewIconTypePB.Icon
            ..value = sampleJsonIcon);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  NotelyViewIcon.fromView(view),
                  Text(NotelyViewIconHelper.sanitizeTitleOnly(view.name)),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('groupName'), findsNothing);
        expect(find.textContaining('interface_essential'), findsNothing);
        expect(find.text('Sprint Hub'), findsOneWidget);
      },
    );
  });

  group('NotelyIconTitleMigration', () {
    test('writes timestamped JSON backup file for migrated records', () async {
      final tempDir = await Directory.systemTemp.createTemp('notely_icon_mig_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final file = await NotelyIconTitleMigration.writeBackupForRecords(
        [
          {
            'kind': 'view',
            'id': 'v1',
            'oldName': '$sampleJsonIcon Alpha',
            'newName': 'Alpha',
          },
        ],
        dirOverride: tempDir,
      );

      expect(await file.exists(), isTrue);
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(decoded['count'], 1);
      expect((decoded['records'] as List).first['newName'], 'Alpha');
    });
  });
}
