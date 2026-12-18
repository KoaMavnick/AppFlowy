import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/presentation/templates/template_gallery_dialog.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('isUntitledStarterTitle shows starter only for empty/untitled names', () {
    expect(NewPageStarterBar.isUntitledStarterTitle(''), isTrue);
    expect(NewPageStarterBar.isUntitledStarterTitle(null), isTrue);
    expect(NewPageStarterBar.isUntitledStarterTitle('Untitled'), isTrue);
    expect(NewPageStarterBar.isUntitledStarterTitle('New page'), isTrue);
    expect(NewPageStarterBar.isUntitledStarterTitle('Blank note'), isTrue);
    expect(NewPageStarterBar.isUntitledStarterTitle('Q3 Roadmap'), isFalse);
    expect(NewPageStarterBar.isUntitledStarterTitle('Script Draft'), isFalse);
  });

  test('TemplateIdRemapper keeps existingRootViewId via refOverrides', () {
    final bundle = TemplateBundle(
      id: 'tpl-in-place',
      name: 'In Place Test',
      description: 'desc',
      rootRef: 'root_home',
      pages: const [
        TemplatePageSpec(refId: 'root_home', title: 'Home'),
        TemplatePageSpec(
          refId: 'child_1',
          title: 'Child',
          parentRef: 'root_home',
        ),
      ],
    );
    final remapper = TemplateIdRemapper.allocate(
      bundle,
      refOverrides: const {'root_home': 'opened-untitled-view-42'},
    );
    expect(remapper.resolve('root_home'), 'opened-untitled-view-42');
    expect(remapper.resolve('child_1'), isNot('opened-untitled-view-42'));
  });

  testWidgets(
      'NewPageStarterBar hides synchronously on pick and applies template/kind in place',
      (tester) async {
    final editorState = EditorState.blank();
    TemplateBundle? appliedBundle;
    bool dismissed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: dismissed
                ? const SizedBox.shrink()
                : NewPageStarterBar(
                    currentViewId: 'view-untitled-1',
                    editorState: editorState,
                    onStarted: () => setState(() => dismissed = true),
                    onApplyBundle: (b) async {
                      appliedBundle = b;
                      await TemplateEngineService.instance
                          .applyRootNodesInPlace(
                        editorState: editorState,
                        resolvedNodes: b.pages.first.documentNodes,
                      );
                    },
                  ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Get started with'), findsOneWidget);
    await tester.tap(find.text('Wiki'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(dismissed, isTrue);
    expect(appliedBundle?.id, isNotNull);
    expect(find.text('Get started with'), findsNothing);
    expect(editorState.document.root.children.length, greaterThan(1));

    // Also verify NotelyPageTemplates.applyKindInPlace on a fresh empty doc
    final scriptEditor = EditorState.blank();
    await NotelyPageTemplates.applyKindInPlace(
      editorState: scriptEditor,
      kind: NotelyPageKind.screenplay,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(scriptEditor.document.root.children.isNotEmpty, isTrue);

    editorState.dispose();
    scriptEditor.dispose();
  });
}
