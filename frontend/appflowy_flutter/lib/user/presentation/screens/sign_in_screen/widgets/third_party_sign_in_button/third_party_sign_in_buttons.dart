import 'dart:io';

import 'package:appflowy/env/cloud_env.dart';
import 'package:appflowy/user/application/sign_in_bloc.dart';
import 'package:appflowy_ui/appflowy_ui.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:universal_platform/universal_platform.dart';

import 'third_party_sign_in_button.dart';

typedef _SignInCallback = void Function(ThirdPartySignInButtonType signInType);

@visibleForTesting
const Key signInWithGoogleButtonKey = Key('signInWithGoogleButton');

class ThirdPartySignInButtons extends StatelessWidget {
  /// Used in DesktopSignInScreen, MobileSignInScreen and SettingThirdPartyLogin
  const ThirdPartySignInButtons({
    super.key,
    this.expanded = false,
  });

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SignInBloc, SignInState>(
      builder: (context, state) {
        final isSubmitting = state.isSubmitting;
        if (UniversalPlatform.isDesktopOrWeb) {
          return _DesktopThirdPartySignIn(
            isSubmitting: isSubmitting,
            onSignIn: (type) => _signIn(context, type.provider),
          );
        } else {
          return _MobileThirdPartySignIn(
            isExpanded: expanded,
            isSubmitting: isSubmitting,
            onSignIn: (type) => _signIn(context, type.provider),
          );
        }
      },
    );
  }

  void _signIn(BuildContext context, String provider) {
    final bloc = context.read<SignInBloc>();
    if (bloc.state.isSubmitting) return;
    bloc.add(
      SignInEvent.signInWithOAuth(platform: provider),
    );
  }
}

class _DesktopThirdPartySignIn extends StatefulWidget {
  const _DesktopThirdPartySignIn({
    required this.onSignIn,
    this.isSubmitting = false,
  });

  final _SignInCallback onSignIn;
  final bool isSubmitting;

  @override
  State<_DesktopThirdPartySignIn> createState() =>
      _DesktopThirdPartySignInState();
}

class _DesktopThirdPartySignInState extends State<_DesktopThirdPartySignIn> {
  bool isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = AppFlowyTheme.of(context);
    if (currentCloudType().isFirebase) {
      return DesktopThirdPartySignInButton(
        key: signInWithGoogleButtonKey,
        type: ThirdPartySignInButtonType.google,
        disabled: widget.isSubmitting,
        isLoading: widget.isSubmitting,
        onTap: () => widget.onSignIn(ThirdPartySignInButtonType.google),
      );
    }
    return Column(
      children: [
        DesktopThirdPartySignInButton(
          key: signInWithGoogleButtonKey,
          type: ThirdPartySignInButtonType.google,
          disabled: widget.isSubmitting,
          isLoading: widget.isSubmitting,
          onTap: () => widget.onSignIn(ThirdPartySignInButtonType.google),
        ),
        VSpace(theme.spacing.l),
        DesktopThirdPartySignInButton(
          type: ThirdPartySignInButtonType.apple,
          disabled: widget.isSubmitting,
          onTap: () => widget.onSignIn(ThirdPartySignInButtonType.apple),
        ),
        ...isExpanded ? _buildExpandedButtons() : _buildCollapsedButtons(),
      ],
    );
  }

  List<Widget> _buildExpandedButtons() {
    final theme = AppFlowyTheme.of(context);
    return [
      VSpace(theme.spacing.l),
      DesktopThirdPartySignInButton(
        type: ThirdPartySignInButtonType.github,
        onTap: () => widget.onSignIn(ThirdPartySignInButtonType.github),
      ),
      VSpace(theme.spacing.l),
      DesktopThirdPartySignInButton(
        type: ThirdPartySignInButtonType.discord,
        onTap: () => widget.onSignIn(ThirdPartySignInButtonType.discord),
      ),
    ];
  }

  List<Widget> _buildCollapsedButtons() {
    final theme = AppFlowyTheme.of(context);
    return [
      VSpace(theme.spacing.l),
      AFGhostTextButton(
        text: 'More options',
        padding: EdgeInsets.zero,
        textColor: (context, isHovering, disabled) {
          if (isHovering) {
            return theme.textColorScheme.actionHover;
          }
          return theme.textColorScheme.action;
        },
        onTap: () {
          setState(() {
            isExpanded = !isExpanded;
          });
        },
      ),
    ];
  }
}

class _MobileThirdPartySignIn extends StatefulWidget {
  const _MobileThirdPartySignIn({
    required this.isExpanded,
    required this.onSignIn,
    this.isSubmitting = false,
  });

  final bool isExpanded;
  final _SignInCallback onSignIn;
  final bool isSubmitting;

  @override
  State<_MobileThirdPartySignIn> createState() =>
      _MobileThirdPartySignInState();
}

class _MobileThirdPartySignInState extends State<_MobileThirdPartySignIn> {
  static const padding = 8.0;

  bool isExpanded = false;

  @override
  void initState() {
    super.initState();

    isExpanded = widget.isExpanded;
  }

  @override
  Widget build(BuildContext context) {
    if (currentCloudType().isFirebase) {
      return MobileThirdPartySignInButton(
        key: signInWithGoogleButtonKey,
        type: ThirdPartySignInButtonType.google,
        disabled: widget.isSubmitting,
        isLoading: widget.isSubmitting,
        onTap: () => widget.onSignIn(ThirdPartySignInButtonType.google),
      );
    }
    return Column(
      children: [
        // only display apple sign in button on iOS
        if (Platform.isIOS) ...[
          MobileThirdPartySignInButton(
            type: ThirdPartySignInButtonType.apple,
            onTap: () => widget.onSignIn(ThirdPartySignInButtonType.apple),
          ),
          const VSpace(padding),
        ],
        MobileThirdPartySignInButton(
          key: signInWithGoogleButtonKey,
          type: ThirdPartySignInButtonType.google,
          onTap: () => widget.onSignIn(ThirdPartySignInButtonType.google),
        ),
        ...isExpanded ? _buildExpandedButtons() : _buildCollapsedButtons(),
      ],
    );
  }

  List<Widget> _buildExpandedButtons() {
    return [
      const VSpace(padding),
      MobileThirdPartySignInButton(
        type: ThirdPartySignInButtonType.github,
        onTap: () => widget.onSignIn(ThirdPartySignInButtonType.github),
      ),
      const VSpace(padding),
      MobileThirdPartySignInButton(
        type: ThirdPartySignInButtonType.discord,
        onTap: () => widget.onSignIn(ThirdPartySignInButtonType.discord),
      ),
    ];
  }

  List<Widget> _buildCollapsedButtons() {
    final theme = AppFlowyTheme.of(context);
    return [
      const VSpace(padding * 2),
      AFGhostTextButton(
        text: 'More options',
        textColor: (context, isHovering, disabled) {
          if (isHovering) {
            return theme.textColorScheme.actionHover;
          }
          return theme.textColorScheme.action;
        },
        onTap: () {
          setState(() {
            isExpanded = !isExpanded;
          });
        },
      ),
    ];
  }
}
