import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/shared/notely_updater.dart';
import 'package:appflowy/startup/tasks/device_info_task.dart';
import 'package:appflowy_ui/appflowy_ui.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';

class SettingsAppVersion extends StatefulWidget {
  const SettingsAppVersion({super.key});

  @override
  State<SettingsAppVersion> createState() => _SettingsAppVersionState();
}

class _SettingsAppVersionState extends State<SettingsAppVersion> {
  bool _checking = false;
  String? _statusMessage;

  Future<void> _checkNotelyUpdates() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _statusMessage = null;
    });
    await NotelyUpdater.checkAndUpdate();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _statusMessage =
          'Checked Notely release channel (${ApplicationInfo.applicationVersion}).';
    });
  }

  void _openLicenses(BuildContext context) {
    showLicensePage(
      context: context,
      applicationName: 'Notely',
      applicationVersion: ApplicationInfo.applicationVersion,
      applicationLegalese:
          'Notely — offline-first personal workspace.\nBuilt on AppFlowy (AGPL-3.0) and open-source Flutter & Rust libraries.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppFlowyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Notely ${ApplicationInfo.applicationVersion}',
          style: theme.textStyle.body.enhanced(
            color: theme.textColorScheme.primary,
          ),
        ),
        VSpace(theme.spacing.xs),
        Text(
          LocaleKeys.settings_accountPage_isUpToDate.tr(),
          style: theme.textStyle.caption.standard(
            color: theme.textColorScheme.secondary,
          ),
        ),
        if (_statusMessage != null) ...[
          VSpace(theme.spacing.xs),
          Text(
            _statusMessage!,
            style: theme.textStyle.caption.standard(
              color: theme.textColorScheme.secondary,
            ),
          ),
        ],
        VSpace(theme.spacing.m),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _checking ? null : _checkNotelyUpdates,
              icon: _checking
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.system_update_alt_rounded, size: 16),
              label: const Text('Check for Notely updates'),
            ),
            OutlinedButton.icon(
              onPressed: () => _openLicenses(context),
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('Open source licenses'),
            ),
          ],
        ),
      ],
    );
  }
}
