import 'package:appflowy/env/cloud_env.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/user/application/sign_in_bloc.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/back_to_login_in_button.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/continue_with_button.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/forgot_password_page.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/title_logo.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/continue_with/verifying_button.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/notely_auth_ui_widgets.dart';
import 'package:appflowy/workspace/presentation/settings/pages/account/password/password_suffix_icon.dart';
import 'package:appflowy_ui/appflowy_ui.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flowy_infra_ui/widget/spacing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ContinueWithPasswordPage extends StatefulWidget {
  const ContinueWithPasswordPage({
    super.key,
    required this.backToLogin,
    required this.email,
    required this.onEnterPassword,
    required this.onForgotPassword,
  });

  final String email;
  final VoidCallback backToLogin;
  final ValueChanged<String> onEnterPassword;
  final VoidCallback onForgotPassword;

  @override
  State<ContinueWithPasswordPage> createState() =>
      _ContinueWithPasswordPageState();
}

class _ContinueWithPasswordPageState extends State<ContinueWithPasswordPage> {
  final passwordController = TextEditingController();
  final inputPasswordKey = GlobalKey<AFTextFieldState>();

  bool _didPopOnSuccess = false;

  @override
  void dispose() {
    passwordController.dispose();
    super.dispose();
  }

  void _submitPassword(bool isSubmitting) {
    if (isSubmitting) return;
    final password = passwordController.text;
    if (password.isEmpty) {
      inputPasswordKey.currentState?.syncError(
        errorText: 'Please enter your password.',
      );
      return;
    }
    inputPasswordKey.currentState?.clearError();
    widget.onEnterPassword(password);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SizedBox(
          width: 320,
          child: BlocConsumer<SignInBloc, SignInState>(
            listener: (context, state) {
              final successOrFail = state.successOrFail;
              if (successOrFail != null && successOrFail.isSuccess) {
                if (!_didPopOnSuccess && Navigator.of(context).canPop()) {
                  _didPopOnSuccess = true;
                  Navigator.of(context).pop();
                }
                return;
              }
              if (successOrFail != null && successOrFail.isFailure) {
                successOrFail.onFailure((error) {
                  final raw = error.msg.trim();
                  final text = raw.isNotEmpty
                      ? raw.replaceFirst('APPROVAL_REQUIRED:', '').trim()
                      : LocaleKeys.signIn_invalidLoginCredentials.tr();
                  inputPasswordKey.currentState?.syncError(errorText: text);
                });
              } else if (state.passwordError != null) {
                inputPasswordKey.currentState?.syncError(
                  errorText: state.passwordError!,
                );
              } else {
                inputPasswordKey.currentState?.clearError();
              }
            },
            builder: (context, state) {
              final isSubmitting = state.isSubmitting;
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Logo and title
                  _buildLogoAndTitle(),

                  // Password input and buttons
                  ..._buildPasswordSection(isSubmitting),

                  // Back to login
                  BackToLoginButton(
                    onTap: isSubmitting ? () {} : widget.backToLogin,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLogoAndTitle() {
    final theme = AppFlowyTheme.of(context);
    return TitleLogo(
      title: LocaleKeys.signIn_enterPassword.tr(),
      informationBuilder: (context) => // email display
          RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: LocaleKeys.signIn_loginAs.tr(),
              style: theme.textStyle.body.standard(
                color: theme.textColorScheme.primary,
              ),
            ),
            TextSpan(
              text: ' ${widget.email}',
              style: theme.textStyle.body.enhanced(
                color: theme.textColorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPasswordSection(bool isSubmitting) {
    final theme = AppFlowyTheme.of(context);
    final iconSize = 20.0;

    return [
      // Password input
      AFTextField(
        key: inputPasswordKey,
        controller: passwordController,
        hintText: LocaleKeys.signIn_enterPassword.tr(),
        autoFocus: true,
        readOnly: isSubmitting,
        obscureText: true,
        autofillHints: const [AutofillHints.password],
        suffixIconConstraints: BoxConstraints.tightFor(
          width: iconSize + theme.spacing.m,
          height: iconSize,
        ),
        suffixIconBuilder: (context, isObscured) => PasswordSuffixIcon(
          isObscured: isObscured,
          onTap: () {
            inputPasswordKey.currentState?.syncObscured(!isObscured);
          },
        ),
        onSubmitted: (_) => _submitPassword(isSubmitting),
      ),
      // todo: ask designer to provide the spacing
      VSpace(8),

      // Forgot password button
      Align(
        alignment: Alignment.centerLeft,
        child: AFGhostTextButton(
          text: LocaleKeys.signIn_forgotPassword.tr(),
          size: AFButtonSize.s,
          padding: EdgeInsets.zero,
          disabled: isSubmitting,
          onTap: isSubmitting ? () {} : () => _pushForgotPasswordPage(),
          textStyle: theme.textStyle.body.standard(
            color: theme.textColorScheme.action,
          ),
          textColor: (context, isHovering, disabled) {
            final theme = AppFlowyTheme.of(context);
            if (isHovering) {
              return theme.textColorScheme.actionHover;
            }
            return theme.textColorScheme.action;
          },
        ),
      ),
      VSpace(theme.spacing.l),

      const SignInStatusBanner(),

      // Continue button
      isSubmitting
          ? const VerifyingButton()
          : ContinueWithButton(
              text: LocaleKeys.web_continue.tr(),
              onTap: () => _submitPassword(isSubmitting),
            ),
      VSpace(20),
    ];
  }

  Future<void> _pushForgotPasswordPage() async {
    final signInBloc = context.read<SignInBloc>();
    if (currentCloudType().isFirebase) {
      signInBloc.add(SignInEvent.forgotPassword(email: widget.email));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Password reset email requested for ${widget.email}. Check your inbox.',
            ),
          ),
        );
      }
      return;
    }
    final baseUrl = await getAppFlowyCloudUrl();

    if (mounted && context.mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: '/forgot-password'),
          builder: (context) => BlocProvider.value(
            value: signInBloc,
            child: ForgotPasswordPage(
              email: widget.email,
              backToLogin: widget.backToLogin,
              baseUrl: baseUrl,
            ),
          ),
        ),
      );
    }
  }
}
