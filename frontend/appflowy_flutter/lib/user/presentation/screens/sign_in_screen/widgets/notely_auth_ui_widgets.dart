import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/user/application/sign_in_bloc.dart';
import 'package:appflowy/user/presentation/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists whether the user explicitly logged out / opened Sign-In,
/// so normal startup NEVER blocks offline workspace access behind a login gate.
class NotelyAuthStartupPolicy {
  const NotelyAuthStartupPolicy._();

  static const String _explicitSignInKey = 'notely_explicit_signin_requested';

  static Future<bool> shouldShowSignInScreenOnBoot() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_explicitSignInKey) ?? false;
  }

  static Future<void> markExplicitSignInRequested(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_explicitSignInKey, value);
  }
}

/// Inline status & error banner displayed on both Desktop and Mobile Sign-In
/// screens whenever `SignInBloc` is submitting or reports a failure.
class SignInStatusBanner extends StatelessWidget {
  const SignInStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SignInBloc, SignInState>(
      builder: (context, state) {
        final theme = Theme.of(context);
        final errorMsg = state.successOrFail?.fold(
          (_) => null,
          (e) => e.msg,
        );

        if (state.isSubmitting) {
          final bloc = context.read<SignInBloc>();
          return ValueListenableBuilder<String?>(
            valueListenable: bloc.activeAuthMessage,
            builder: (context, activeMsg, _) {
              final label = (activeMsg != null && activeMsg.isNotEmpty)
                  ? activeMsg
                  : 'Signing in (15s timeout)...';
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        bloc.add(const SignInEvent.cancel());
                      },
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              );
            },
          );
        }

        if (errorMsg == null || errorMsg.trim().isEmpty) {
          return const SizedBox.shrink();
        }

        final isCancel = errorMsg.startsWith('Cancelled:');
        final isApproval = errorMsg.startsWith('APPROVAL_REQUIRED:');
        final displayMsg = isApproval
            ? errorMsg.replaceFirst('APPROVAL_REQUIRED:', '').trim()
            : errorMsg;
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: (isCancel || isApproval)
                ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
                : theme.colorScheme.errorContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (isCancel || isApproval)
                  ? theme.dividerColor
                  : theme.colorScheme.error.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isApproval
                    ? Icons.verified_user_outlined
                    : (isCancel ? Icons.info_outline : Icons.error_outline),
                size: 18,
                color: isApproval
                    ? theme.colorScheme.primary
                    : (isCancel
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.error),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isApproval)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 2),
                        child: Text(
                          'Owner Verification Required',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    Text(
                      displayMsg,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: (isCancel || isApproval)
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Interactive dialogs for Firebase Create Account, Password Reset, and
/// Passwordless Email-Link Sign-In on both Linux and Android.
class FirebaseAuthExtrasRow extends StatelessWidget {
  const FirebaseAuthExtrasRow({
    super.key,
    required this.emailController,
  });

  final TextEditingController emailController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        TextButton(
          onPressed: () => _openCreateAccountDialog(context),
          child: Text(
            'Create account',
            style: TextStyle(fontSize: 12.5, color: theme.colorScheme.primary),
          ),
        ),
        TextButton(
          onPressed: () => _openPasswordResetDialog(context),
          child: Text(
            'Reset password',
            style: TextStyle(fontSize: 12.5, color: theme.colorScheme.primary),
          ),
        ),
        TextButton(
          onPressed: () => _openEmailLinkDialog(context),
          child: Text(
            'Sign in via email link',
            style: TextStyle(fontSize: 12.5, color: theme.colorScheme.primary),
          ),
        ),
      ],
    );
  }

  Future<void> _openCreateAccountDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController(text: emailController.text.trim());
    final passCtrl = TextEditingController();
    final auth = getIt<AuthService>();
    if (auth is! FirebaseAuthService) return;

    String? error;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Create Notely Account'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Display name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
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
                    labelText: 'Password (min 6 chars)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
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
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() {
                        busy = true;
                        error = null;
                      });
                      final res = await auth.signUp(
                        name: nameCtrl.text.trim(),
                        email: emailCtrl.text.trim(),
                        password: passCtrl.text,
                      );
                      await res.fold(
                        (profile) async {
                          await NotelyAuthStartupPolicy.markExplicitSignInRequested(false);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Account created! Verification email sent.',
                                ),
                              ),
                            );
                            await getIt<AuthRouter>()
                                .goHomeScreen(context, profile);
                          }
                        },
                        (err) async {
                          if (ctx.mounted) {
                            setState(() {
                              busy = false;
                              error = err.msg;
                            });
                          }
                        },
                      );
                    },
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Create Account'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    emailCtrl.dispose();
    passCtrl.dispose();
  }

  Future<void> _openPasswordResetDialog(BuildContext context) async {
    final emailCtrl = TextEditingController(text: emailController.text.trim());
    final auth = getIt<AuthService>();
    if (auth is! FirebaseAuthService) return;
    String? feedback;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Reset Password'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Account email',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (feedback != null) ...[
                  const SizedBox(height: 10),
                  Text(feedback!, style: const TextStyle(fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      final res = await auth
                          .sendPasswordResetEmail(emailCtrl.text.trim());
                      if (ctx.mounted) {
                        setState(() {
                          busy = false;
                          feedback = res.fold(
                            (_) =>
                                'Password reset email sent. Check your inbox.',
                            (err) => err.msg,
                          );
                        });
                      }
                    },
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Send Reset Email'),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
  }

  Future<void> _openEmailLinkDialog(BuildContext context) async {
    final emailCtrl = TextEditingController(text: emailController.text.trim());
    final linkCtrl = TextEditingController();
    final auth = getIt<AuthService>();
    if (auth is! FirebaseAuthService) return;
    String? statusMsg;
    bool linkSent = false;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Passwordless Email Link Sign-In'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Firebase sends a sign-in link to your email (no built-in numeric OTP). Send the link, then paste the received link or oobCode below.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (linkSent) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: linkCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Paste full sign-in link or oobCode',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                if (statusMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(statusMsg!, style: const TextStyle(fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
            if (!linkSent)
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() {
                          busy = true;
                          statusMsg = null;
                        });
                        final res = await auth.signInWithMagicLink(
                          email: emailCtrl.text.trim(),
                        );
                        if (ctx.mounted) {
                          setState(() {
                            busy = false;
                            res.fold(
                              (_) {
                                linkSent = true;
                                statusMsg =
                                    'Link sent to ${emailCtrl.text.trim()}.';
                              },
                              (err) => statusMsg = err.msg,
                            );
                          });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Send Link'),
              )
            else
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() {
                          busy = true;
                          statusMsg = null;
                        });
                        final res = await auth.completeEmailLinkSignIn(
                          email: emailCtrl.text.trim(),
                          oobCodeOrLink: linkCtrl.text.trim(),
                        );
                        await res.fold(
                          (profile) async {
                            await NotelyAuthStartupPolicy.markExplicitSignInRequested(false);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (context.mounted) {
                              await getIt<AuthRouter>()
                                  .goHomeScreen(context, profile);
                            }
                          },
                          (err) async {
                            if (ctx.mounted) {
                              setState(() {
                                busy = false;
                                statusMsg = err.msg;
                              });
                            }
                          },
                        );
                      },
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Complete Sign-In'),
              ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
    linkCtrl.dispose();
  }
}
