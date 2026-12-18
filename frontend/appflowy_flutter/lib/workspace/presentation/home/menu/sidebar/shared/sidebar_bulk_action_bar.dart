import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/workspace/application/sidebar/space/space_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/home/menu/sidebar/shared/sidebar_selection_service.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Compact bulk action bar shown at the bottom of the sidebar whenever
/// multi-select mode or checkbox selection is active.
class SidebarBulkActionBar extends StatelessWidget {
  const SidebarBulkActionBar({super.key});

  Future<void> _confirmAndDelete(BuildContext context, int count) async {
    await showConfirmDeletionDialog(
      context: context,
      name: '$count selected page${count == 1 ? '' : 's'}',
      description:
          'Move the selected pages (and any nested pages inside them) to Trash?',
      onConfirm: () {
        SidebarSelectionService.instance.bulkDeleteSelected(context);
      },
    );
  }

  Future<void> _showBulkMoveDialog(BuildContext context) async {
    final spaceState = context.read<SpaceBloc?>()?.state;
    final allViews = await ViewBackendService.getAllViews()
        .fold<List<ViewPB>>((r) => r.items, (_) => []);
    final currentSpace = spaceState?.currentSpace;

    if (!context.mounted) return;
    final selected = await showDialog<ViewPB>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Move Selected Pages To'),
        content: SizedBox(
          width: 360,
          height: 360,
          child: ListView(
            children: [
              if (currentSpace != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.workspaces_outlined, size: 18),
                  title: Text(
                    currentSpace.name.isEmpty
                        ? 'Workspace Root'
                        : '${currentSpace.name} (Root)',
                  ),
                  onTap: () => Navigator.of(dialogContext).pop(currentSpace),
                ),
              const Divider(height: 8),
              for (final v in allViews.where(
                (v) =>
                    !SidebarSelectionService.instance.selectedIds.contains(v.id),
              ))
                ListTile(
                  dense: true,
                  leading: NotelyViewIcon.fromView(
                    v,
                  ),
                  title: Text(
                    v.nameOrDefault,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.of(dialogContext).pop(v),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected != null && context.mounted) {
      await SidebarSelectionService.instance.bulkMoveSelected(
        context,
        targetParent: selected,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final svc = SidebarSelectionService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        svc.selectionModeNotifier,
        svc.selectedIdsNotifier,
      ]),
      builder: (context, _) {
        final active = svc.isSelectionMode;
        final count = svc.selectedIds.length;
        if (!active && count == 0) return const SizedBox.shrink();

        final theme = Theme.of(context);
        return Container(
          margin: const EdgeInsets.fromLTRB(8, 4, 8, 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '$count selected',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: svc.selectAllVisible,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        'All',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: svc.exitSelectionMode,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        'Done',
                        style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                      ),
                      onPressed:
                          count == 0 ? null : () => _showBulkMoveDialog(context),
                      icon: const Icon(Icons.drive_file_move_outlined, size: 14),
                      label: const Text('Move', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: theme.colorScheme.error,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                      ),
                      onPressed: count == 0
                          ? null
                          : () => _confirmAndDelete(context, count),
                      icon: const Icon(Icons.delete_outline_rounded, size: 14),
                      label:
                          const Text('Delete', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
