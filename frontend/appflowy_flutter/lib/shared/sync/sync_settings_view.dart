import 'dart:async';
import 'dart:io';

import 'package:appflowy/shared/sync/platform_sync_coordinator.dart';
import 'package:appflowy/shared/sync/sync_engine.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/user/application/sign_in_bloc.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/continue_with_email_and_password.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/notely_auth_ui_widgets.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/third_party_sign_in_button/third_party_sign_in_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Compact status pill/row showing real-time sync state (`Synced`, `Syncing`,
/// `Offline`, `Paused`, `Attention Needed`) and opening Sync Settings /
/// Conflict Center on tap without blocking editing.
class NotelySyncStatusBadge extends StatelessWidget {
  const NotelySyncStatusBadge({
    super.key,
    this.compact = false,
    this.onTapOverride,
  });

  final bool compact;
  final VoidCallback? onTapOverride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<SyncStatusSnapshot>(
      valueListenable: NotelySyncEngine.instance.statusNotifier,
      builder: (context, status, _) {
        final (icon, label, accent) = switch (status.kind) {
          SyncStateKind.synced => (
              Icons.cloud_done_outlined,
              status.pendingOutboxCount > 0
                  ? 'Pending (${status.pendingOutboxCount})'
                  : 'Synced',
              theme.colorScheme.primary,
            ),
          SyncStateKind.syncing => (
              Icons.sync,
              status.isBootstrapping
                  ? 'Syncing ${(status.bootstrapProgress * 100).round()}%'
                  : 'Syncing...',
              theme.colorScheme.primary,
            ),
          SyncStateKind.paused => (
              Icons.pause_circle_outline,
              'Paused',
              theme.colorScheme.onSurfaceVariant,
            ),
          SyncStateKind.offline => (
              Icons.cloud_off_outlined,
              status.pendingOutboxCount > 0
                  ? 'Offline (${status.pendingOutboxCount})'
                  : 'Offline',
              theme.colorScheme.onSurfaceVariant,
            ),
          SyncStateKind.error => (
              Icons.error_outline,
              'Sync issue',
              theme.colorScheme.error,
            ),
          SyncStateKind.signedOut => (
              Icons.cloud_queue_outlined,
              'Local only',
              theme.colorScheme.onSurfaceVariant,
            ),
        };

        final badgeLabel = status.unresolvedConflicts > 0
            ? '$label · ${status.unresolvedConflicts} conflict${status.unresolvedConflicts == 1 ? '' : 's'}'
            : label;

        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTapOverride ?? () => showNotelySyncDialog(context),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 4 : 6,
            ),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: status.kind == SyncStateKind.error
                    ? theme.colorScheme.error.withValues(alpha: 0.5)
                    : theme.dividerColor.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Icon(icon, size: compact ? 14 : 15, color: accent),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    badgeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: status.kind == SyncStateKind.error
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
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

Future<void> showNotelySyncDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.sync_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sync & Conflict Center',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            const Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: NotelySyncSettingsView(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class NotelySyncSettingsView extends StatefulWidget {
  const NotelySyncSettingsView({super.key});

  @override
  State<NotelySyncSettingsView> createState() => _NotelySyncSettingsViewState();
}

class _NotelySyncSettingsViewState extends State<NotelySyncSettingsView> {
  bool? _ignoringBatteryOpt;
  bool _dryRunning = false;
  SyncDryRunReport? _lastDryRun;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      unawaited(_checkBatteryOpt());
    }
  }

  Future<void> _checkBatteryOpt() async {
    final res =
        await PlatformSyncCoordinator.instance.isIgnoringBatteryOptimizations();
    if (mounted) {
      setState(() => _ignoringBatteryOpt = res);
    }
  }

  Future<void> _runDryCheck() async {
    setState(() => _dryRunning = true);
    try {
      final report = await NotelySyncEngine.instance.dryRunSync();
      if (mounted) {
        setState(() => _lastDryRun = report);
      }
    } finally {
      if (mounted) setState(() => _dryRunning = false);
    }
  }

  Future<void> _confirmResetAndResync() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset & Re-Sync From Cloud?'),
        content: const Text(
          'Notely will first create a timestamped local backup of your preferences '
          'and encrypted vaults, then clear local sync cursors and re-download '
          'all remote changes from Firestore.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Backup & Re-Sync'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await NotelySyncEngine.instance.resetAndResyncFromCloud();
    }
  }

  bool _isAuthSyncError(String err) {
    final lower = err.toLowerCase();
    return lower.contains('401') ||
        lower.contains('403') ||
        lower.contains('permission') ||
        lower.contains('session') ||
        lower.contains('sign-in') ||
        lower.contains('approval');
  }

  Future<void> _openReverifySignInDialog() async {
    final auth = getIt<AuthService>();
    String? refreshNote = auth is FirebaseAuthService
        ? null
        : 'Sign in below to re-verify your session.';
    bool refreshing = auth is FirebaseAuthService;

    await showDialog<void>(
      context: context,
      builder: (ctx) => BlocProvider<SignInBloc>(
        create: (_) => getIt<SignInBloc>(),
        child: BlocListener<SignInBloc, SignInState>(
          listener: (ctx, state) {
            state.successOrFail?.fold(
              (_) {
                if (ctx.mounted) Navigator.of(ctx).pop();
                unawaited(
                  NotelySyncEngine.instance.syncNow(skipHeadCheck: true),
                );
              },
              (_) {},
            );
          },
          child: StatefulBuilder(
            builder: (ctx, setDialogState) {
              if (refreshing && auth is FirebaseAuthService) {
                refreshing = false;
                unawaited(() async {
                  final refreshed = await auth.forceRefreshSession();
                  if (!ctx.mounted) return;
                  if (refreshed != null) {
                    setDialogState(() {
                      refreshNote =
                          'Session token refreshed (${refreshed.email.isNotEmpty ? refreshed.email : refreshed.uid}). '
                          'You can retry sync or sign in again below.';
                    });
                  } else {
                    setDialogState(() {
                      refreshNote =
                          'Could not refresh existing token. Sign in below to re-verify your session.';
                    });
                  }
                }());
              }
              return AlertDialog(
                title: const Text('Re-verify Cloud Sync Sign-In'),
                content: SizedBox(
                  width: 380,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (refreshNote != null) ...[
                          Text(
                            refreshNote!,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                        ] else ...[
                          const Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Checking and refreshing current session...',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        const SignInStatusBanner(),
                        const ContinueWithEmailAndPassword(),
                        const SizedBox(height: 12),
                        const ThirdPartySignInButtons(),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Close'),
                  ),
                  FilledButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      unawaited(
                        NotelySyncEngine.instance.syncNow(skipHeadCheck: true),
                      );
                    },
                    child: const Text('Retry Sync'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _formatTimestamp(int ms) {
    if (ms <= 0) return 'Never yet';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final borderColor = theme.dividerColor.withValues(alpha: 0.45);

    return ValueListenableBuilder<SyncStatusSnapshot>(
      valueListenable: NotelySyncEngine.instance.statusNotifier,
      builder: (context, status, _) {
        final isSyncing = status.kind == SyncStateKind.syncing;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionCard(
              borderColor: borderColor,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const NotelySyncStatusBadge(compact: true),
                      const Spacer(),
                      OutlinedButton.icon(
                        onPressed: isSyncing
                            ? null
                            : () => NotelySyncEngine.instance
                                .syncNow(skipHeadCheck: true),
                        icon: const Icon(Icons.sync, size: 16),
                        label: Text(isSyncing ? 'Syncing...' : 'Sync Now'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: status.kind == SyncStateKind.signedOut
                            ? null
                            : () => NotelySyncEngine.instance
                                .setPaused(!status.paused),
                        child: Text(status.paused ? 'Resume' : 'Pause'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 20,
                    runSpacing: 8,
                    children: [
                      _MetricLabel(
                        title: 'Last Synced',
                        value: _formatTimestamp(status.lastSuccessMs),
                      ),
                      _MetricLabel(
                        title: 'Pending Changes',
                        value: '${status.pendingOutboxCount}',
                      ),
                      _MetricLabel(
                        title: 'Pending Media',
                        value: '${status.pendingMediaCount}',
                      ),
                      _MetricLabel(
                        title: 'Conflicts',
                        value: '${status.unresolvedConflicts}',
                      ),
                    ],
                  ),
                  if (status.isBootstrapping) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: status.bootstrapProgress),
                    const SizedBox(height: 4),
                    Text(
                      'Initial device bootstrap ${(status.bootstrapProgress * 100).round()}%...',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (status.lastError != null &&
                      status.lastError!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color:
                            theme.colorScheme.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color:
                              theme.colorScheme.error.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: theme.colorScheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              status.lastError!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_isAuthSyncError(status.lastError!))
                                TextButton(
                                  onPressed: _openReverifySignInDialog,
                                  child: const Text('Re-verify'),
                                ),
                              TextButton(
                                onPressed: isSyncing
                                    ? null
                                    : () => NotelySyncEngine.instance
                                        .syncNow(skipHeadCheck: true),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: _dryRunning ||
                                status.kind == SyncStateKind.signedOut
                            ? null
                            : _runDryCheck,
                        icon: const Icon(Icons.fact_check_outlined, size: 16),
                        label: Text(
                          _dryRunning ? 'Checking...' : 'Dry-Run & Backup',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: status.kind == SyncStateKind.signedOut
                            ? null
                            : _confirmResetAndResync,
                        icon: const Icon(Icons.restore_outlined, size: 16),
                        label: const Text('Reset & Re-Sync'),
                      ),
                    ],
                  ),
                  if (_lastDryRun != null) ...[
                    const Divider(height: 16),
                    Text(
                      'Dry-run preview: ${_lastDryRun!.toUploadCount} upload, '
                      '${_lastDryRun!.toDownloadCount} download, '
                      '${_lastDryRun!.conflictCount} conflict(s). '
                      'Local backup saved at ${_lastDryRun!.backupPath}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SectionCard(
              borderColor: borderColor,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Background & Media',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sync media on Wi-Fi only'),
                    subtitle: const Text(
                      'Applies to audio, video & large attachments >5 MB.',
                    ),
                    value: status.wifiOnlyMedia,
                    onChanged: (v) =>
                        NotelySyncEngine.instance.setWifiOnlyMedia(v),
                  ),
                  if (Platform.isLinux)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Keep running in system tray when window is closed',
                      ),
                      subtitle: const Text(
                        'Background sync continues via StatusNotifier tray. Use Ctrl+Q or tray Quit to flush & exit.',
                      ),
                      value: status.keepInTrayOnClose,
                      onChanged: (v) =>
                          PlatformSyncCoordinator.instance.setKeepInTray(v),
                    ),
                  if (Platform.isAndroid) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Background battery activity (Doze)'),
                      subtitle: Text(
                        _ignoringBatteryOpt == true
                            ? 'Unrestricted — Android allows prompt WorkManager & FCM background sync.'
                            : 'Battery optimization active — allow unrestricted background activity for reliable closed-app sync.',
                      ),
                      trailing: OutlinedButton(
                        onPressed: () async {
                          await PlatformSyncCoordinator.instance
                              .openBatteryOptimizationSettings();
                          await _checkBatteryOpt();
                        },
                        child: const Text('Configure'),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Android notification permission'),
                      subtitle: const Text(
                        'Used for sync reminders and Android 13+ background status alerts.',
                      ),
                      trailing: OutlinedButton(
                        onPressed: () => PlatformSyncCoordinator.instance
                            .requestNotificationPermission(),
                        child: const Text('Allow'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _buildMediaQueueSection(theme, borderColor),
            const SizedBox(height: 14),
            _buildConflictCenterSection(theme, borderColor),
            const SizedBox(height: 14),
            _buildDevicesSection(theme, borderColor),
            const SizedBox(height: 14),
            _buildErrorLogSection(theme, borderColor),
          ],
        );
      },
    );
  }

  Widget _buildMediaQueueSection(ThemeData theme, Color borderColor) {
    final queue = NotelySyncEngine.instance.mediaQueue;
    if (queue == null) return const SizedBox.shrink();
    return ValueListenableBuilder<List<SyncMediaTask>>(
      valueListenable: queue.tasksNotifier,
      builder: (context, tasks, _) {
        if (tasks.isEmpty) return const SizedBox.shrink();
        return _SectionCard(
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Media & Attachments Queue (${tasks.length})',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              for (final t in tasks.take(8))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    t.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${t.state.name} · ${(t.byteSize / 1024).toStringAsFixed(1)} KB',
                  ),
                  trailing: t.state == SyncMediaTransferState.remotePlaceholder
                      ? TextButton(
                          onPressed: () => queue.requestDownload(t.mediaId),
                          child: const Text('Download'),
                        )
                      : t.state == SyncMediaTransferState.failed
                          ? TextButton(
                              onPressed: () => queue.processQueue(),
                              child: const Text('Retry'),
                            )
                          : Icon(
                              t.state == SyncMediaTransferState.completed
                                  ? Icons.check_circle_outline
                                  : Icons.hourglass_bottom_outlined,
                              size: 16,
                            ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildConflictCenterSection(ThemeData theme, Color borderColor) {
    return ValueListenableBuilder<List<ConflictCopyRecord>>(
      valueListenable: NotelySyncEngine.instance.conflictsNotifier,
      builder: (context, conflicts, _) {
        final open = conflicts.where((c) => !c.resolved).toList();
        return _SectionCard(
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Conflict Center (${open.length})',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              if (open.isEmpty)
                Text(
                  'No unresolved conflicts.',
                  style: theme.textTheme.bodySmall,
                )
              else
                for (final c in open) ...[
                  const Divider(height: 16),
                  Text(
                    '${c.title} (${c.itemType.id})',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _DiffBox(
                          header: 'This device (${c.localDeviceId})',
                          summary: c.localSummary,
                          borderColor: borderColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _DiffBox(
                          header: 'Remote (${c.remoteDeviceId})',
                          summary: c.remoteSummary,
                          borderColor: borderColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => NotelySyncEngine.instance
                            .resolveConflictKeepLocal(c.conflictId),
                        child: const Text('Keep Mine'),
                      ),
                      OutlinedButton(
                        onPressed: () => NotelySyncEngine.instance
                            .resolveConflictKeepRemote(c.conflictId),
                        child: const Text('Use Remote'),
                      ),
                      TextButton(
                        onPressed: () => NotelySyncEngine.instance
                            .resolveConflictKeepBoth(c.conflictId),
                        child: const Text('Keep Both'),
                      ),
                    ],
                  ),
                ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildDevicesSection(ThemeData theme, Color borderColor) {
    return ValueListenableBuilder<List<SyncDeviceInfo>>(
      valueListenable: NotelySyncEngine.instance.devicesNotifier,
      builder: (context, devices, _) {
        return _SectionCard(
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Devices (${devices.length})',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              if (devices.isEmpty)
                Text(
                  'Devices appear here after your first cloud sync.',
                  style: theme.textTheme.bodySmall,
                )
              else
                for (final d in devices)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      d.platform == 'android'
                          ? Icons.smartphone_outlined
                          : Icons.computer_outlined,
                      size: 18,
                    ),
                    title: Text(d.isCurrent ? '${d.name} (This device)' : d.name),
                    subtitle: Text(
                      '${d.platform} · Last seen ${_formatTimestamp(d.lastSeenMs)}',
                    ),
                    trailing: d.isCurrent
                        ? null
                        : TextButton(
                            onPressed: () => NotelySyncEngine.instance
                                .removeDevice(d.deviceId),
                            child: const Text('Remove'),
                          ),
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildErrorLogSection(ThemeData theme, Color borderColor) {
    return ValueListenableBuilder<List<SyncErrorEntry>>(
      valueListenable: NotelySyncEngine.instance.errorsNotifier,
      builder: (context, errors, _) {
        return _SectionCard(
          borderColor: borderColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Recent Sync Log (${errors.length})',
                    style: theme.textTheme.titleSmall,
                  ),
                  const Spacer(),
                  if (errors.isNotEmpty)
                    TextButton(
                      onPressed: () => NotelySyncEngine.instance.journal?.clearErrors(),
                      child: const Text('Clear'),
                    ),
                ],
              ),
              if (errors.isEmpty)
                Text('No sync errors recorded.', style: theme.textTheme.bodySmall)
              else
                for (final e in errors.take(10))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '[${_formatTimestamp(e.timestampMs)}] ${e.message}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.borderColor,
    required this.child,
  });

  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: child,
    );
  }
}

class _MetricLabel extends StatelessWidget {
  const _MetricLabel({
    required this.title,
    required this.value,
  });

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _DiffBox extends StatelessWidget {
  const _DiffBox({
    required this.header,
    required this.summary,
    required this.borderColor,
  });

  final String header;
  final String summary;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            header,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
