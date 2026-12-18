import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_auth_rest_client.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/user/application/auth/notely_access_approval_service.dart';
import 'package:appflowy/user/application/sign_in_bloc.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/continue_with_email_and_password.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/notely_auth_ui_widgets.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/third_party_sign_in_button/third_party_sign_in_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Account & Security management card for Settings -> Account on both
/// Desktop and Mobile:
/// - Session mode (Signed-in Firebase account vs Offline Local workspace)
/// - Email verification status + resend/refresh
/// - Linked providers (Google, Email/Password) with link / unlink (guards last provider)
/// - Re-authenticated Change Email, Change Password, and Delete Account
/// - Honest TOTP 2FA notice (`requires Identity Platform setup`)
class NotelyAccountSecuritySection extends StatefulWidget {
  const NotelyAccountSecuritySection({
    super.key,
    required this.onAuthStateChanged,
  });

  final VoidCallback onAuthStateChanged;

  @override
  State<NotelyAccountSecuritySection> createState() =>
      _NotelyAccountSecuritySectionState();
}

class _NotelyAccountSecuritySectionState
    extends State<NotelyAccountSecuritySection> {
  FirebaseAuthService? get _firebaseAuth {
    final service = getIt<AuthService>();
    return service is FirebaseAuthService ? service : null;
  }

  bool _loading = true;
  FirebaseAccountInfo? _account;
  String? _statusMessage;
  bool _isError = false;
  bool _isOwnerAdmin = false;
  bool _loadingApprovals = false;
  List<AccessRequestEntry> _accessRequests = const [];
  List<ApprovedUserEntry> _approvedUsers = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final auth = _firebaseAuth;
    if (auth == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final session = await auth.readSavedSession();
    if (session == null) {
      if (mounted) {
        setState(() {
          _account = null;
          _isOwnerAdmin = false;
          _accessRequests = const [];
          _approvedUsers = const [];
          _loading = false;
        });
      }
      return;
    }
    final res = await auth.fetchAccountInfo();
    final isAdmin = await auth.approvalService.isOwnerAdmin(
      uid: session.uid,
      idToken: session.idToken,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _isOwnerAdmin = isAdmin;
      res.fold(
        (info) {
          _account = info;
          _statusMessage = null;
          _isError = false;
        },
        (err) {
          _account = null;
          _statusMessage = err.msg;
          _isError = true;
        },
      );
    });
    if (isAdmin) {
      await _loadApprovals();
    }
  }

  Future<void> _loadApprovals() async {
    final auth = _firebaseAuth;
    if (auth == null) return;
    final session = await auth.readSavedSession();
    if (session == null) return;
    setState(() => _loadingApprovals = true);
    try {
      final requests =
          await auth.approvalService.listAccessRequests(session.idToken);
      final approved =
          await auth.approvalService.listApprovedUsers(session.idToken);
      if (!mounted) return;
      setState(() {
        _accessRequests = requests;
        _approvedUsers = approved;
        _loadingApprovals = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingApprovals = false);
      _setError('Could not load approval requests: $e');
    }
  }

  Future<void> _approveRequest(AccessRequestEntry req) async {
    final auth = _firebaseAuth;
    if (auth == null) return;
    final session = await auth.readSavedSession();
    if (session == null) return;
    try {
      await auth.approvalService.approveUser(
        ownerUid: session.uid,
        ownerIdToken: session.idToken,
        request: req,
      );
      if (!mounted) return;
      _setSuccess(
        'Approved ${req.email.isNotEmpty ? req.email : req.uid}.',
        _account,
      );
      await _loadApprovals();
    } catch (e) {
      _setError('Failed approving user: $e');
    }
  }

  Future<void> _rejectOrRevoke({
    required String targetUid,
    String email = '',
    String displayName = '',
  }) async {
    final auth = _firebaseAuth;
    if (auth == null) return;
    final session = await auth.readSavedSession();
    if (session == null) return;
    try {
      await auth.approvalService.rejectOrRevokeUser(
        ownerIdToken: session.idToken,
        targetUid: targetUid,
        email: email,
        displayName: displayName,
      );
      if (!mounted) return;
      _setSuccess(
        'Revoked/declined ${email.isNotEmpty ? email : targetUid}.',
        _account,
      );
      await _loadApprovals();
    } catch (e) {
      _setError('Failed updating user access: $e');
    }
  }

  Future<String?> _promptReauth(FirebaseAccountInfo info) async {
    final auth = _firebaseAuth;
    if (auth == null) return null;
    final passCtrl = TextEditingController();
    String? errorText;
    bool busy = false;

    final token = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Re-authenticate to Continue'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sensitive account changes require verifying your identity first (${info.email}).',
                  style: const TextStyle(fontSize: 12.5),
                ),
                if (info.hasPassword) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                if (errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorText!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(ctx).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            if (info.hasGoogle)
              OutlinedButton.icon(
                icon: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login, size: 16),
                label: Text(busy ? 'Verifying...' : 'Verify with Google'),
                onPressed: busy
                    ? null
                    : () async {
                        setState(() {
                          busy = true;
                          errorText = null;
                        });
                        final res = await auth.reauthenticateWithGoogle();
                        res.fold(
                          (idToken) => Navigator.of(ctx).pop(idToken),
                          (err) => setState(() {
                            busy = false;
                            errorText = err.msg;
                          }),
                        );
                      },
              ),
            if (info.hasPassword)
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() {
                          busy = true;
                          errorText = null;
                        });
                        final res = await auth.reauthenticateWithPassword(
                          email: info.email,
                          password: passCtrl.text,
                        );
                        res.fold(
                          (idToken) => Navigator.of(ctx).pop(idToken),
                          (err) => setState(() {
                            busy = false;
                            errorText = err.msg;
                          }),
                        );
                      },
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Verify Password'),
              ),
          ],
        ),
      ),
    );
    passCtrl.dispose();
    return token;
  }

  Future<void> _linkEmailPassword(FirebaseAccountInfo info) async {
    final fresh = await _promptReauth(info);
    if (fresh == null || !mounted) return;

    final emailCtrl = TextEditingController(text: info.email);
    final passCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link Email & Password'),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'New password (min 6 chars)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Link'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final res = await _firebaseAuth!.linkEmailAndPassword(
        freshIdToken: fresh,
        email: emailCtrl.text.trim(),
        password: passCtrl.text,
      );
      res.fold(
        (updated) => _setSuccess('Email/password sign-in linked.', updated),
        (err) => _setError(err.msg),
      );
    }
    emailCtrl.dispose();
    passCtrl.dispose();
  }

  Future<void> _linkGoogle(FirebaseAccountInfo info) async {
    final fresh = await _promptReauth(info);
    if (fresh == null) return;
    final res = await _firebaseAuth!.linkGoogleAccount(freshIdToken: fresh);
    res.fold(
      (updated) => _setSuccess('Google account linked.', updated),
      (err) => _setError(err.msg),
    );
  }

  Future<void> _unlinkProvider(
    FirebaseAccountInfo info,
    String providerId,
    String label,
  ) async {
    if (!info.canUnlinkAnyProvider) {
      _setError('Cannot unlink your last sign-in method.');
      return;
    }
    final fresh = await _promptReauth(info);
    if (fresh == null) return;
    final res = await _firebaseAuth!.unlinkProvider(
      freshIdToken: fresh,
      providerId: providerId,
    );
    res.fold(
      (updated) => _setSuccess('Unlinked $label.', updated),
      (err) => _setError(err.msg),
    );
  }

  Future<void> _changeEmail(FirebaseAccountInfo info) async {
    final fresh = await _promptReauth(info);
    if (fresh == null || !mounted) return;
    final ctrl = TextEditingController(text: info.email);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Email Address'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'New email address',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Update Email'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      final res = await _firebaseAuth!.changeEmail(
        freshIdToken: fresh,
        newEmail: ctrl.text.trim(),
      );
      res.fold(
        (_) => _refresh(),
        (err) => _setError(err.msg),
      );
    }
    ctrl.dispose();
  }

  Future<void> _changePassword(FirebaseAccountInfo info) async {
    final fresh = await _promptReauth(info);
    if (fresh == null || !mounted) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Password'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New password (min 6 chars)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Update Password'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.isNotEmpty) {
      final res = await _firebaseAuth!.changePassword(
        freshIdToken: fresh,
        newPassword: ctrl.text,
      );
      res.fold(
        (_) => _setSuccess('Password updated cleanly.', info),
        (err) => _setError(err.msg),
      );
    }
    ctrl.dispose();
  }

  Future<void> _deleteAccount(FirebaseAccountInfo info) async {
    final fresh = await _promptReauth(info);
    if (fresh == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Firebase Account'),
        content: const Text(
          'This permanently deletes your Firebase authentication account. Your local offline Notely files on this device remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete Account'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final res = await _firebaseAuth!.deleteFirebaseAccount(
        freshIdToken: fresh,
      );
      res.fold(
        (_) {
          setState(() {
            _account = null;
            _statusMessage =
                'Firebase account deleted. Workspace remains available offline.';
            _isError = false;
          });
          widget.onAuthStateChanged();
        },
        (err) => _setError(err.msg),
      );
    }
  }

  void _setSuccess(String msg, [FirebaseAccountInfo? updated]) {
    if (!mounted) return;
    setState(() {
      if (updated != null) {
        _account = updated;
      }
      _statusMessage = msg;
      _isError = false;
    });
  }

  void _setError(String msg) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _isError = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = _firebaseAuth;
    if (auth == null) return const SizedBox.shrink();
    final theme = Theme.of(context);

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(),
      );
    }

    final info = _account;
    if (info == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Offline Local Mode (No Firebase Account Connected)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            const SizedBox(height: 6),
            Text(
              'All notes, projects, and databases work fully offline. Connect an account whenever you want cloud sync across Linux and Android.',
              style: TextStyle(
                fontSize: 12.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMessage!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: _isError
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            BlocProvider<SignInBloc>(
              create: (_) => getIt<SignInBloc>(),
              child: BlocListener<SignInBloc, SignInState>(
                listener: (ctx, state) {
                  if (state.isSubmitting && _statusMessage != null) {
                    setState(() {
                      _statusMessage = null;
                      _isError = false;
                    });
                  }
                  state.successOrFail?.fold(
                    (_) {
                      _refresh();
                      widget.onAuthStateChanged();
                    },
                    (err) => _setError(err.msg),
                  );
                },
                child: const Column(
                  children: [
                    ContinueWithEmailAndPassword(),
                    SizedBox(height: 12),
                    SignInStatusBanner(),
                    ThirdPartySignInButtons(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.email.isNotEmpty ? info.email : info.uid,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          info.emailVerified
                              ? Icons.verified_outlined
                              : Icons.mark_email_unread_outlined,
                          size: 15,
                          color: info.emailVerified
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          info.emailVerified
                              ? 'Email verified'
                              : 'Email not verified',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!info.emailVerified)
                TextButton(
                  onPressed: () async {
                    final res = await auth.sendEmailVerification();
                    res.fold(
                      (_) => _setSuccess('Verification email sent.', info),
                      (err) => _setError(err.msg),
                    );
                  },
                  child: const Text('Send verification'),
                ),
              IconButton(
                tooltip: 'Refresh security status',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12.5,
                color: _isError
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
          ],
          const Divider(height: 22),
          const Text(
            'Linked Sign-In Methods',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 8),
          _ProviderRow(
            icon: Icons.g_mobiledata,
            title: 'Google Sign-In',
            linked: info.hasGoogle,
            canUnlink: info.canUnlinkAnyProvider,
            onLink: () => _linkGoogle(info),
            onUnlink: () =>
                _unlinkProvider(info, 'google.com', 'Google Sign-In'),
          ),
          const SizedBox(height: 8),
          _ProviderRow(
            icon: Icons.password_outlined,
            title: 'Email & Password',
            linked: info.hasPassword,
            canUnlink: info.canUnlinkAnyProvider,
            onLink: () => _linkEmailPassword(info),
            onUnlink: () =>
                _unlinkProvider(info, 'password', 'Email & Password'),
          ),
          const Divider(height: 22),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.alternate_email, size: 16),
                label: const Text('Change Email'),
                onPressed: () => _changeEmail(info),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.lock_reset, size: 16),
                label: const Text('Change Password'),
                onPressed: () => _changePassword(info),
              ),
              OutlinedButton.icon(
                icon: Icon(
                  Icons.delete_forever_outlined,
                  size: 16,
                  color: theme.colorScheme.error,
                ),
                label: Text(
                  'Delete Account',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onPressed: () => _deleteAccount(info),
              ),
            ],
          ),
          const Divider(height: 22),
          if (_isOwnerAdmin) ...[
            _buildOwnerApprovalsSection(theme),
            const Divider(height: 22),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Two-Factor Authentication (TOTP 2FA) — Requires Identity Platform Setup',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  FirebaseAuthService.totpMfaSetupNote,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerApprovalsSection(ThemeData theme) {
    final pending = _accessRequests
        .where((r) => r.status == 'pending')
        .toList(growable: false);
    final approved = _approvedUsers
        .where((u) => u.approved)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.verified_user_outlined, size: 17),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'Owner Access Approvals',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            if (_loadingApprovals)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                tooltip: 'Refresh approval requests',
                onPressed: _loadApprovals,
                icon: const Icon(Icons.refresh, size: 17),
              ),
          ],
        ),
        Text(
          'New sign-ups and unapproved accounts cannot sign in or sync until verified by you.',
          style: TextStyle(
            fontSize: 11.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        if (pending.isEmpty)
          Text(
            'No pending verification requests.',
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          ...pending.map(
            (req) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            req.email.isNotEmpty ? req.email : req.uid,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (req.displayName.isNotEmpty ||
                              req.deviceInfo.isNotEmpty)
                            Text(
                              [
                                if (req.displayName.isNotEmpty) req.displayName,
                                if (req.deviceInfo.isNotEmpty) req.deviceInfo,
                              ].join(' • '),
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => _rejectOrRevoke(
                        targetUid: req.uid,
                        email: req.email,
                        displayName: req.displayName,
                      ),
                      child: const Text('Decline'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => _approveRequest(req),
                      child: const Text('Approve'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (approved.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text(
            'Approved Users',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
          const SizedBox(height: 4),
          ...approved.map(
            (u) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      u.email.isNotEmpty ? u.email : u.uid,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _rejectOrRevoke(
                      targetUid: u.uid,
                      email: u.email,
                      displayName: u.displayName,
                    ),
                    child: Text(
                      'Revoke',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.icon,
    required this.title,
    required this.linked,
    required this.canUnlink,
    required this.onLink,
    required this.onUnlink,
  });

  final IconData icon;
  final String title;
  final bool linked;
  final bool canUnlink;
  final VoidCallback onLink;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 13),
          ),
        ),
        if (linked)
          Tooltip(
            message: canUnlink
                ? 'Unlink $title'
                : 'Cannot unlink your last remaining sign-in method',
            child: OutlinedButton(
              onPressed: canUnlink ? onUnlink : null,
              child: const Text('Unlink'),
            ),
          )
        else
          FilledButton.tonal(
            onPressed: onLink,
            child: const Text('Link'),
          ),
      ],
    );
  }
}
