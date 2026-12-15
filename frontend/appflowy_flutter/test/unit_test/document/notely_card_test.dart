import 'dart:io';

import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_column_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_columns_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/mention/mention_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/mention/mention_page_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_card_block.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NotelyCard & NotelyCardGroup blocks', () {
    test('notelyCardNode defaults optional fields cleanly and stays backward compatible', () {
      final minimal = Node(
        type: NotelyCardBlockKeys.type,
        attributes: const {NotelyCardBlockKeys.title: 'Legacy Card'},
      );
      expect(
        NotelyCardTargetType.fromId(
          minimal.attributes[NotelyCardBlockKeys.targetType]?.toString(),
        ),
        NotelyCardTargetType.none,
      );
      expect(minimal.attributes[NotelyCardBlockKeys.description], isNull);
      expect(minimal.attributes[NotelyCardBlockKeys.coverImage], isNull);

      final full = notelyCardNode(
        title: 'Project Hub',
        description: 'Links to main database',
        icon: '🗂️',
        targetType: NotelyCardTargetType.database,
        targetId: 'db-123',
      );
      expect(full.type, NotelyCardBlockKeys.type);
      expect(full.attributes[NotelyCardBlockKeys.title], 'Project Hub');
      expect(full.attributes[NotelyCardBlockKeys.description], 'Links to main database');
      expect(full.attributes[NotelyCardBlockKeys.icon], '🗂️');
      expect(full.attributes[NotelyCardBlockKeys.targetType], 'database');
      expect(full.attributes[NotelyCardBlockKeys.targetId], 'db-123');
    });

    test('notelyCardGroupNode clamps column count between 2 and 4', () {
      final low = notelyCardGroupNode(columns: 1);
      final high = notelyCardGroupNode(columns: 9);
      expect(low.attributes[NotelyCardGroupBlockKeys.columns], 2);
      expect(high.attributes[NotelyCardGroupBlockKeys.columns], 4);
      expect(low.children.length, 2);
    });

    test('NotelyCardTargetType maps ViewLayoutPB correctly', () {
      final docView = ViewPB()
        ..id = 'v1'
        ..name = 'Notes'
        ..layout = ViewLayoutPB.Document;
      final dbView = ViewPB()
        ..id = 'v2'
        ..name = 'Tasks'
        ..layout = ViewLayoutPB.Grid;

      expect(NotelyCardTargetType.fromView(docView), NotelyCardTargetType.page);
      expect(NotelyCardTargetType.fromView(dbView), NotelyCardTargetType.database);
    });

    test('slash menu items expose searchable Card and Card Group names', () {
      expect(cardSlashMenuItem.name.toLowerCase(), contains('card'));
      expect(cardGroupSlashMenuItem.name.toLowerCase(), contains('card'));
    });

    test('NotelyCardTargetResolver detects missing files and resolves URLs', () async {
      final tempDir = Directory.systemTemp.createTempSync('notely_card_test_');
      try {
        final existingFile = File('${tempDir.path}/sample.txt')
          ..writeAsStringSync('hello');

        final resolvedExisting = await NotelyCardTargetResolver.resolve({
          NotelyCardBlockKeys.title: 'Sample',
          NotelyCardBlockKeys.targetType: NotelyCardTargetType.file.name,
          NotelyCardBlockKeys.targetId: existingFile.path,
        });
        expect(resolvedExisting.isMissing, isFalse);

        final resolvedMissing = await NotelyCardTargetResolver.resolve({
          NotelyCardBlockKeys.title: 'Deleted',
          NotelyCardBlockKeys.targetType: NotelyCardTargetType.file.name,
          NotelyCardBlockKeys.targetId: '${tempDir.path}/does_not_exist.txt',
        });
        expect(resolvedMissing.isMissing, isTrue);

        final resolvedUrl = await NotelyCardTargetResolver.resolve({
          NotelyCardBlockKeys.title: 'Docs',
          NotelyCardBlockKeys.targetType: NotelyCardTargetType.url.name,
          NotelyCardBlockKeys.targetId: 'https://example.com',
        });
        expect(resolvedUrl.isMissing, isFalse);
        expect(resolvedUrl.title, 'Docs');
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('convertPageMentionToCard replaces standalone mention paragraph with card', () async {
      final mention = pageMentionNode('view-42');
      final doc = Document.blank()..insert([0], [mention]);
      final editorState = EditorState(document: doc);
      final targetView = ViewPB()
        ..id = 'view-42'
        ..name = 'Roadmap'
        ..layout = ViewLayoutPB.Document;

      await convertPageMentionToCard(editorState, targetView, mention, 0);

      final node = editorState.getNodeAtPath([0])!;
      expect(node.type, NotelyCardBlockKeys.type);
      expect(node.attributes[NotelyCardBlockKeys.title], 'Roadmap');
      expect(node.attributes[NotelyCardBlockKeys.targetType], NotelyCardTargetType.page.name);
      expect(node.attributes[NotelyCardBlockKeys.targetId], 'view-42');
    });

    test('convertPageMentionToCard keeps surrounding text when converting inline mention', () async {
      final inlineNode = paragraphNode(
        delta: Delta(
          operations: [
            TextInsert('See '),
            TextInsert(
              MentionBlockKeys.mentionChar,
              attributes: MentionBlockKeys.buildMentionPageAttributes(
                mentionType: MentionType.page,
                pageId: 'view-99',
                blockId: null,
              ),
            ),
          ],
        ),
      );
      final doc = Document.blank()..insert([0], [inlineNode]);
      final editorState = EditorState(document: doc);
      final targetView = ViewPB()
        ..id = 'view-99'
        ..name = 'Database'
        ..layout = ViewLayoutPB.Grid;

      await convertPageMentionToCard(editorState, targetView, inlineNode, 4);

      expect(editorState.getNodeAtPath([0])?.delta?.toPlainText(), 'See ');
      final card = editorState.getNodeAtPath([1])!;
      expect(card.type, NotelyCardBlockKeys.type);
      expect(card.attributes[NotelyCardBlockKeys.targetType], NotelyCardTargetType.database.name);
      expect(card.attributes[NotelyCardBlockKeys.targetId], 'view-99');
    });

    test('cards inside simple_columns work cleanly in document tree', () {
      final columns = simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.5,
            children: [notelyCardNode(title: 'Left Card')],
          ),
          simpleColumnNode(
            ratio: 0.5,
            children: [notelyCardNode(title: 'Right Card')],
          ),
        ],
      );
      final doc = Document.blank()..insert([0], [columns]);
      final state = EditorState(document: doc);

      expect(
        state.getNodeAtPath([0, 0, 0])?.attributes[NotelyCardBlockKeys.title],
        'Left Card',
      );
      expect(
        state.getNodeAtPath([0, 1, 0])?.attributes[NotelyCardBlockKeys.title],
        'Right Card',
      );
    });
  });
}
