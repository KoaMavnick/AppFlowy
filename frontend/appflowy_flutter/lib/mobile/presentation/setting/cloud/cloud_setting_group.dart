import 'package:appflowy/env/cloud_env.dart';
import 'package:appflowy/mobile/presentation/setting/cloud/appflowy_cloud_page.dart';
import 'package:appflowy/mobile/presentation/setting/widgets/mobile_setting_group_widget.dart';
import 'package:appflowy/mobile/presentation/setting/widgets/mobile_setting_item_widget.dart';
import 'package:appflowy/mobile/presentation/setting/widgets/mobile_setting_trailing.dart';
import 'package:appflowy/shared/sync/sync_engine.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/shared/sync/sync_settings_view.dart';
import 'package:appflowy/workspace/presentation/settings/widgets/setting_cloud.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class CloudSettingGroup extends StatelessWidget {
  const CloudSettingGroup({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: getAuthenticatorType(),
      builder: (context, snapshot) {
        final cloudType = snapshot.data ?? AuthenticatorType.appflowyCloud;
        final name = titleFromCloudType(cloudType);
        return ValueListenableBuilder<SyncStatusSnapshot>(
          valueListenable: NotelySyncEngine.instance.statusNotifier,
          builder: (context, syncStatus, _) {
            final conflictText = syncStatus.unresolvedConflicts > 0
                ? ' (${syncStatus.unresolvedConflicts} conflicts)'
                : '';
            return MobileSettingGroup(
              groupTitle: 'Sync & Cloud',
              settingItemList: [
                MobileSettingItem(
                  name: 'Sync Settings & Conflicts$conflictText',
                  trailing: MobileSettingTrailing(
                    text: syncStatus.kind.name,
                  ),
                  onTap: () => showNotelySyncDialog(context),
                ),
                MobileSettingItem(
                  name: 'Cloud backend',
                  trailing: MobileSettingTrailing(
                    text: name,
                  ),
                  onTap: () => context.push(AppFlowyCloudPage.routeName),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
