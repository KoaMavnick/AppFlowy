import 'package:appflowy/mobile/application/mobile_router.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/header/document_cover_widget.dart';
import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';
import 'package:universal_platform/universal_platform.dart';

/// Tracks active template-edit sessions so users can edit any custom template
/// in the real Notely editor with a visible "Template Edit Mode" banner and
/// save changes without mutating any previously instantiated workspace pages.
class TemplateEditSessionService {
  TemplateEditSessionService._();

  static final TemplateEditSessionService instance =
      TemplateEditSessionService._();

  final ValueNotifier<Map<String, TemplateBundle>> sessionsNotifier =
      ValueNotifier<Map<String, TemplateBundle>>({});

  TemplateBundle? sessionForView(String viewId) =>
      sessionsNotifier.value[viewId];

  Future<ViewPB?> openTemplateForEditing(
    BuildContext context,
    TemplateBundle source,
  ) async {
    final target = source.isBuiltIn
        ? await TemplateEngineService.instance.duplicateTemplate(
            source,
            newName: '${source.name} (Custom)',
          )
        : source;

    final rootPage = target.pages
            .firstWhereOrNull((p) => p.refId == target.rootRef) ??
        target.pages.firstOrNull;
    final remapper = TemplateIdRemapper.allocate(target);
    final rawNodes = rootPage != null
        ? remapper.remapNodes(rootPage.documentNodes)
        : [paragraphNode().toJson()];
    final doc = Document.fromJson({
      'document': {
        'type': 'page',
        'children': rawNodes.isEmpty ? [paragraphNode().toJson()] : rawNodes,
      },
    });
    if (rootPage?.coverType != null && rootPage!.coverType!.isNotEmpty) {
      doc.root.updateAttributes({
        DocumentHeaderBlockKeys.coverType: rootPage.coverType,
        if (rootPage.coverDetails != null)
          DocumentHeaderBlockKeys.coverDetails: rootPage.coverDetails,
      });
    }
    final bytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
    final scratchId = 'tpl_edit_${nanoid(12)}';

    final viewRes = await ViewBackendService.createOrphanView(
      viewId: scratchId,
      layoutType: ViewLayoutPB.Document,
      name: target.name,
      desc: 'Template Edit Mode',
      initialDataBytes: bytes,
    );
    final view = viewRes.fold<ViewPB?>((v) => v, (_) => null);
    if (view == null) return null;

    if (target.icon.isNotEmpty) {
      await ViewBackendService.updateViewIcon(
        view: view,
        viewIcon: EmojiIconData.emoji(target.icon),
      );
    }

    sessionsNotifier.value = {
      ...sessionsNotifier.value,
      view.id: target,
    };

    if (!context.mounted) return view;
    if (UniversalPlatform.isMobile) {
      await context.pushView(view);
    } else if (getIt.isRegistered<TabsBloc>()) {
      getIt<TabsBloc>().openTab(view);
    }
    return view;
  }

  Future<TemplateBundle?> saveEditedTemplate(
    BuildContext context, {
    required String viewId,
    EditorState? editorState,
  }) async {
    final navigator = Navigator.maybeOf(context);
    final existing = sessionsNotifier.value[viewId];
    if (existing == null) return null;

    final view = await ViewBackendService.getView(viewId)
        .then((r) => r.fold<ViewPB?>((v) => v, (_) => null));

    Document? doc = editorState?.document;
    doc ??= await DocumentService()
        .getDocument(documentId: viewId)
        .fold<Document?>((pb) => pb.toDocument(), (_) => null);
    if (doc == null) return null;

    final updated = await TemplateEngineService.instance
        .updateCustomTemplateFromEditorDocument(
      template: existing,
      title: (view != null && view.name.trim().isNotEmpty)
          ? view.name
          : existing.name,
      icon: (view != null && view.icon.value.isNotEmpty)
          ? view.icon.value
          : existing.icon,
      document: doc,
    );

    final next = Map<String, TemplateBundle>.from(sessionsNotifier.value);
    next.remove(viewId);
    sessionsNotifier.value = next;

    await _cleanupScratchView(navigator, viewId);
    showToastNotification(message: 'Saved template "${updated.name}"');
    return updated;
  }

  Future<void> cancelEditing(
    BuildContext context, {
    required String viewId,
  }) async {
    if (!sessionsNotifier.value.containsKey(viewId)) return;
    final navigator = Navigator.maybeOf(context);
    final next = Map<String, TemplateBundle>.from(sessionsNotifier.value);
    next.remove(viewId);
    sessionsNotifier.value = next;
    await _cleanupScratchView(navigator, viewId);
  }

  Future<void> _cleanupScratchView(
    NavigatorState? navigator,
    String viewId,
  ) async {
    if (UniversalPlatform.isMobile) {
      if (navigator != null && navigator.canPop()) {
        navigator.pop();
      }
    } else if (getIt.isRegistered<TabsBloc>()) {
      getIt<TabsBloc>().add(TabsEvent.closeTab(viewId));
    }
    await ViewBackendService.deleteView(viewId: viewId);
  }
}

/// Top banner rendered inside [DocumentPage] when a template is open in
/// dedicated Template-Edit Mode.
class TemplateEditModeBanner extends StatelessWidget {
  const TemplateEditModeBanner({
    super.key,
    required this.viewId,
    this.editorState,
  });

  final String viewId;
  final EditorState? editorState;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, TemplateBundle>>(
      valueListenable: TemplateEditSessionService.instance.sessionsNotifier,
      builder: (context, sessions, _) {
        final bundle = sessions[viewId];
        if (bundle == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Material(
          color: theme.colorScheme.primary.withValues(alpha: 0.1),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: theme.colorScheme.primary.withValues(alpha: 0.3),
                ),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.edit_note_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Editing Template: "${bundle.name}" — changes do not alter previously created pages',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: theme.textTheme.bodyMedium?.color,
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () =>
                          TemplateEditSessionService.instance.cancelEditing(
                        context,
                        viewId: viewId,
                      ),
                      child: const Text('Discard'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () =>
                          TemplateEditSessionService.instance.saveEditedTemplate(
                        context,
                        viewId: viewId,
                        editorState: editorState,
                      ),
                      icon: const Icon(Icons.save_outlined, size: 16),
                      label: const Text('Save Template'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
