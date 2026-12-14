import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';

class ViewDatabaseButton extends StatelessWidget {
  const ViewDatabaseButton({super.key, required this.view});

  final ViewPB view;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: FlowyTooltip(
        message: 'Linked database: ${view.name} (open source)',
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () {
            getIt<TabsBloc>().add(
              TabsEvent.openPlugin(
                plugin: view.plugin(),
                view: view,
              ),
            );
          },
          child: Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              color: Theme.of(context).hoverColor.withValues(alpha: 0.6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FlowySvg(
                  FlowySvgs.database_fullscreen_s,
                  size: Size.square(14),
                ),
                const SizedBox(width: 4),
                Text(
                  'Linked',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).hintColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
