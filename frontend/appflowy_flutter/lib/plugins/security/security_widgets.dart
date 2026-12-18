import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/plugins/security/shake_to_lock_service.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flutter/material.dart';
import 'package:universal_platform/universal_platform.dart';

/// Wraps a workspace root screen with inactivity tracking and the App Lock
/// screen when enabled and locked.
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  final TextEditingController _pinCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    SecurityVaultService.instance.initialize();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _attemptUnlock() async {
    final ok = await SecurityVaultService.instance.unlockAppWithPassword(
      _pinCtrl.text,
    );
    if (!mounted) return;
    if (ok) {
      _pinCtrl.clear();
      setState(() => _error = null);
    } else {
      setState(() => _error = 'Incorrect PIN or password.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => SecurityVaultService.instance.recordActivity(),
      child: ValueListenableBuilder<bool>(
        valueListenable: SecurityVaultService.instance.appLockedNotifier,
        builder: (context, locked, _) {
          return Stack(
            children: [
              widget.child,
              if (locked)
                Positioned.fill(
                  child: Material(
                    color: theme.scaffoldBackgroundColor,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Card(
                          elevation: 4,
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 40,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Notely is Locked',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Enter your App Lock password or PIN to continue.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: theme.hintColor,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                TextField(
                                  controller: _pinCtrl,
                                  obscureText: true,
                                  autofocus: true,
                                  decoration: InputDecoration(
                                    labelText: 'PIN / Password',
                                    errorText: _error,
                                    isDense: true,
                                    border: const OutlineInputBorder(),
                                  ),
                                  onSubmitted: (_) => _attemptUnlock(),
                                ),
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    onPressed: _attemptUnlock,
                                    child: const Text('Unlock Notely'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class NotelySecuritySettingsSection extends StatefulWidget {
  const NotelySecuritySettingsSection({super.key});

  @override
  State<NotelySecuritySettingsSection> createState() =>
      _NotelySecuritySettingsSectionState();
}

class _NotelySecuritySettingsSectionState
    extends State<NotelySecuritySettingsSection> {
  final TextEditingController _pinCtrl = TextEditingController();
  late AppLockConfig _cfg = SecurityVaultService.instance.config;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    ShakeToLockService.instance.initialize();
    SecurityVaultService.instance.initialize().then((_) {
      if (mounted) {
        setState(() {
          _cfg = SecurityVaultService.instance.config;
          _ready = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    return SettingsCategory(
      title: 'Security & App Lock',
      description:
          'Protect your local Notely workspace with an App Lock PIN/password and auto-lock timeout.',
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable App Lock'),
          value: _cfg.enabled,
          onChanged: (v) async {
            if (!v) {
              await SecurityVaultService.instance.configureAppLock(
                enabled: false,
              );
              if (mounted) setState(() => _cfg = SecurityVaultService.instance.config);
            } else {
              setState(() => _cfg = _cfg.copyWith(enabled: true));
            }
          },
        ),
        if (_cfg.enabled) ...[
          TextField(
            controller: _pinCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Set / Change PIN or Password',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            // ignore: deprecated_member_use
            value: _cfg.autoLockMinutes,
            decoration: const InputDecoration(
              labelText: 'Auto-lock inactivity timeout',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 minute')),
              DropdownMenuItem(value: 5, child: Text('5 minutes')),
              DropdownMenuItem(value: 15, child: Text('15 minutes')),
              DropdownMenuItem(value: 0, child: Text('Never (manual only)')),
            ],
            onChanged: (mins) {
              if (mins != null) {
                setState(() => _cfg = _cfg.copyWith(autoLockMinutes: mins));
              }
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () async {
                  await SecurityVaultService.instance.configureAppLock(
                    enabled: true,
                    newPinOrPassword:
                        _pinCtrl.text.isEmpty ? null : _pinCtrl.text,
                    autoLockMinutes: _cfg.autoLockMinutes,
                    biometricsEnabled: _cfg.biometricsEnabled,
                  );
                  _pinCtrl.clear();
                  if (context.mounted) {
                    setState(() => _cfg = SecurityVaultService.instance.config);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('App Lock settings saved.')),
                    );
                  }
                },
                child: const Text('Save App Lock'),
              ),
              OutlinedButton.icon(
                onPressed: SecurityVaultService.instance.lockAppNow,
                icon: const Icon(Icons.lock_rounded, size: 15),
                label: const Text('Lock Now'),
              ),
            ],
          ),
        ],
        if (UniversalPlatform.isAndroid) ...[
          const Divider(height: 18),
          ValueListenableBuilder<bool>(
            valueListenable: ShakeToLockService.instance.enabledNotifier,
            builder: (context, shakeEnabled, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Shake to lock (Android)'),
                    subtitle: Text(
                      _cfg.enabled
                          ? 'Shake phone to save edits and lock Notely immediately.'
                          : 'No App Lock set yet — shaking sends Notely safely to background.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                    value: shakeEnabled,
                    onChanged: (v) async {
                      await ShakeToLockService.instance.setEnabled(v);
                      if (v && !_cfg.enabled && context.mounted) {
                        setState(() => _cfg = _cfg.copyWith(enabled: true));
                      }
                    },
                  ),
                  if (shakeEnabled)
                    ValueListenableBuilder<double>(
                      valueListenable:
                          ShakeToLockService.instance.sensitivityNotifier,
                      builder: (context, sens, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Shake sensitivity (${sens.round()} / 5)',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          Slider(
                            value: sens,
                            min: 1,
                            max: 5,
                            divisions: 4,
                            label: '${sens.round()}',
                            onChanged: (val) =>
                                ShakeToLockService.instance.setSensitivity(val),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

/// Dialog for encrypting/locking or decrypting/unlocking an individual page or
/// wiki locally using AES-256-GCM.
Future<void> showPageEncryptionDialog(
  BuildContext context, {
  required ViewPB view,
}) async {
  await SecurityVaultService.instance.initialize();
  if (!context.mounted) return;
  final isLocked = SecurityVaultService.instance.isViewLocked(view.id);
  final pwCtrl = TextEditingController();
  final hintCtrl = TextEditingController(
    text: SecurityVaultService.instance.getHint(view.id),
  );
  final existingHint = SecurityVaultService.instance.getHint(view.id);
  bool hideTitle = SecurityVaultService.instance.isTitleHiddenSetting(view.id);
  String? errorMsg;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(
          isLocked
              ? 'Unlock Encrypted Page'
              : 'Encrypt & Lock Page (AES-256-GCM)',
        ),
        content: SizedBox(
          width: 410,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isLocked)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: Theme.of(ctx)
                        .colorScheme
                        .error
                        .withValues(alpha: 0.10),
                    border: Border.all(
                      color: Theme.of(ctx)
                          .colorScheme
                          .error
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Text(
                    'WARNING: If you forget this password, this encrypted page CANNOT be recovered. Encrypted ciphertext syncs across your signed-in devices, and the key is derived locally on each device. Locked pages are excluded from search content previews, AI context, and exports.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              if (isLocked && existingHint.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Password hint: $existingHint',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(ctx).hintColor,
                    ),
                  ),
                ),
              TextField(
                controller: pwCtrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Encryption Password',
                  errorText: errorMsg,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (!isLocked) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: hintCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Password Hint (optional)',
                    hintText: 'Stored unencrypted for recovery reminders',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Hide title when locked',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                  ),
                  subtitle: const Text(
                    'Replaces the sidebar title with "Locked Note" while locked. Hiding the title means this page cannot be found by title search.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: hideTitle,
                  onChanged: (v) => setLocal(() => hideTitle = v),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final pw = pwCtrl.text;
              if (pw.length < 4) {
                setLocal(() => errorMsg = 'Use at least 4 characters.');
                return;
              }
              try {
                if (isLocked) {
                  await SecurityVaultService.instance.unlockAndDecryptView(
                    viewId: view.id,
                    password: pw,
                  );
                } else {
                  Map<String, dynamic>? docJson;
                  final active = NotelyActiveEditorRegistry.get(view.id);
                  if (active != null) {
                    docJson = active.document.toJson();
                  } else {
                    final res = await DocumentService().openDocument(
                      documentId: view.id,
                    );
                    res.fold(
                      (pb) => docJson = pb.toDocument()?.toJson(),
                      (_) {},
                    );
                  }
                  if (docJson == null) {
                    setLocal(() => errorMsg = 'Could not read document.');
                    return;
                  }
                  await SecurityVaultService.instance.encryptViewDocument(
                    viewId: view.id,
                    password: pw,
                    documentJson: docJson!,
                    hideTitle: hideTitle,
                    passwordHint: hintCtrl.text,
                    view: view,
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (isLocked &&
                    context.mounted &&
                    SecurityVaultService.instance.legacyRenameNeededNotifier.value
                        .contains(view.id)) {
                  await showLegacyLockedRenameDialog(context, view: view);
                }
              } catch (e) {
                setLocal(() => errorMsg = e.toString());
              }
            },
            child: Text(isLocked ? 'Unlock Page' : 'Encrypt & Lock'),
          ),
        ],
      ),
    ),
  );
  pwCtrl.dispose();
  hintCtrl.dispose();
}

/// Prompts the user to manually rename a page whose title was replaced by
/// `'Locked Note'` by an older version before this fix.
Future<void> showLegacyLockedRenameDialog(
  BuildContext context, {
  required ViewPB view,
}) async {
  final ctrl = TextEditingController(
    text: view.name == 'Locked Note' ? '' : view.name,
  );
  final nextName = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Rename Legacy Locked Page'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Page title',
          hintText: 'Enter a title for this page',
          isDense: true,
          border: OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.of(ctx).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Keep "Locked Note"'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text),
          child: const Text('Rename'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  SecurityVaultService.instance.clearLegacyRenameFlag(view.id);
  if (nextName != null && nextName.trim().isNotEmpty) {
    await ViewBackendService.updateView(
      viewId: view.id,
      name: nextName.trim(),
    );
  }
}
