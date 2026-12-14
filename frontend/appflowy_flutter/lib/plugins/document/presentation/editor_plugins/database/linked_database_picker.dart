import 'package:appflowy/plugins/database/widgets/database_layout_ext.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/base/insert_page_command.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';

class _DbOption {
  const _DbOption({
    required this.databaseId,
    required this.viewId,
    required this.name,
  });

  final String databaseId;
  final String viewId;
  final String name;
}

/// Shows an offline picker for embedding a linked view of any existing database
/// inside a document, choosing both the source database and initial layout.
Future<void> showLinkedDatabasePickerDialog({
  required BuildContext context,
  required EditorState editorState,
  required String parentViewId,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _LinkedDatabasePickerDialog(
      editorState: editorState,
      parentViewId: parentViewId,
    ),
  );
}

class _LinkedDatabasePickerDialog extends StatefulWidget {
  const _LinkedDatabasePickerDialog({
    required this.editorState,
    required this.parentViewId,
  });

  final EditorState editorState;
  final String parentViewId;

  @override
  State<_LinkedDatabasePickerDialog> createState() =>
      _LinkedDatabasePickerDialogState();
}

class _LinkedDatabasePickerDialogState
    extends State<_LinkedDatabasePickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<_DbOption> _databases = [];
  DatabaseLayoutPB _selectedLayout = DatabaseLayoutPB.Grid;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadDatabases();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadDatabases() async {
    final metas = await DatabaseEventGetDatabases()
        .send()
        .fold<List<DatabaseMetaPB>>((s) => s.items, (_) => []);
    final items = await Future.wait(
      metas.map((meta) async {
        final name = await ViewBackendService.getView(meta.viewId).fold<String>(
          (view) => view.name.isEmpty ? 'Untitled Database' : view.name,
          (_) => 'Untitled Database',
        );
        return _DbOption(
          databaseId: meta.databaseId,
          viewId: meta.viewId,
          name: name,
        );
      }),
    );

    if (!mounted) return;
    setState(() {
      _databases = items;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _databases
        : _databases
            .where((d) => d.name.toLowerCase().contains(query))
            .toList();

    return Dialog(
      child: SizedBox(
        width: 440,
        height: 440,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: FlowyText.semibold(
                      'Insert linked database view',
                      fontSize: 15,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const VSpace(8),
              FlowyText.regular(
                'View layout',
                fontSize: 11,
                color: Theme.of(context).hintColor,
              ),
              const VSpace(6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: DatabaseLayoutPB.values.map((layout) {
                  final selected = layout == _selectedLayout;
                  return ChoiceChip(
                    label: Text(
                      layout.layoutName,
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: selected,
                    onSelected: (_) => setState(() => _selectedLayout = layout),
                  );
                }).toList(),
              ),
              const VSpace(10),
              TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Filter databases...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const VSpace(8),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator.adaptive(),
                      )
                    : filtered.isEmpty
                        ? Center(
                            child: FlowyText.regular(
                              'No matching databases found',
                              color: Theme.of(context).hintColor,
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final item = filtered[index];
                              return ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.table_chart_outlined,
                                  size: 18,
                                ),
                                title: FlowyText.medium(item.name),
                                subtitle: FlowyText.regular(
                                  'Inserts independent ${_selectedLayout.layoutName.toLowerCase()} view',
                                  fontSize: 11,
                                  color: Theme.of(context).hintColor,
                                ),
                                onTap: () async {
                                  Navigator.of(context).pop();
                                  await widget.editorState
                                      .insertLinkedDatabaseView(
                                    parentViewId: widget.parentViewId,
                                    databaseId: item.databaseId,
                                    databaseName: item.name,
                                    databaseLayout: _selectedLayout,
                                  );
                                },
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
