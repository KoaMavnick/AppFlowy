import 'package:appflowy/core/frameless_window.dart';
import 'package:flutter/material.dart';

import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/presentation/home/home_sizes.dart';
import 'package:appflowy/workspace/presentation/home/tabs/flowy_tab.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class TabsManager extends StatelessWidget {
  const TabsManager({super.key, required this.onIndexChanged});

  final void Function(int) onIndexChanged;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<TabsBloc, TabsState>(
      listenWhen: (prev, curr) =>
          prev.currentIndex != curr.currentIndex || prev.pages != curr.pages,
      listener: (context, state) => onIndexChanged(state.currentIndex),
      builder: (context, state) {
        if (state.pages == 1) {
          return const SizedBox.shrink();
        }

        final isAllPinned = state.isAllPinned;

        return Container(
          alignment: Alignment.bottomLeft,
          height: HomeSizes.tabBarHeight,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          child: MoveWindowDetector(
            child: Row(
              children: [
                for (int index = 0;
                    index < state.pageManagers.length;
                    index++)
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: HomeSizes.tabBarWidth,
                      ),
                      child: DragTarget<int>(
                        onWillAcceptWithDetails: (details) =>
                            details.data != index,
                        onAcceptWithDetails: (details) => context
                            .read<TabsBloc>()
                            .reorderTab(details.data, index),
                        builder: (context, candidateData, _) {
                          final pm = state.pageManagers[index];
                          final isDropTarget = candidateData.isNotEmpty;
                          return Draggable<int>(
                            data: index,
                            axis: Axis.horizontal,
                            feedback: Material(
                              elevation: 4,
                              borderRadius: BorderRadius.circular(6),
                              child: Opacity(
                                opacity: 0.9,
                                child: SizedBox(
                                  width: 160,
                                  height: HomeSizes.tabBarHeight,
                                  child: FlowyTab(
                                    pageManager: pm,
                                    isCurrent: state.currentPageManager == pm,
                                    isAllPinned: isAllPinned,
                                    onTap: () {},
                                  ),
                                ),
                              ),
                            ),
                            child: DecoratedBox(
                              decoration: isDropTarget
                                  ? BoxDecoration(
                                      border: Border(
                                        left: BorderSide(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          width: 2,
                                        ),
                                      ),
                                    )
                                  : const BoxDecoration(),
                              child: FlowyTab(
                                key: ValueKey('tab-${pm.plugin.id}'),
                                pageManager: pm,
                                isCurrent: state.currentPageManager == pm,
                                isAllPinned: isAllPinned,
                                onTap: () {
                                  if (state.currentPageManager != pm) {
                                    onIndexChanged(index);
                                  }
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
