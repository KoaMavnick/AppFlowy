import 'package:appflowy/env/cloud_env.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/workspace/application/user/settings_user_bloc.dart';
import 'package:appflowy/workspace/presentation/settings/pages/about/app_version.dart';
import 'package:appflowy/workspace/presentation/settings/pages/account/account.dart';
import 'package:appflowy/workspace/presentation/settings/pages/account/account_security_section.dart';
import 'package:appflowy/workspace/presentation/settings/pages/account/email/email_section.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_body.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category.dart';
import 'package:appflowy_backend/protobuf/flowy-user/user_profile.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-user/workspace.pb.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SettingsAccountView extends StatefulWidget {
  const SettingsAccountView({
    super.key,
    required this.userProfile,
    required this.didLogin,
    required this.didLogout,
  });

  final UserProfilePB userProfile;

  // Called when the user signs in from the setting dialog
  final VoidCallback didLogin;

  // Called when the user logout in the setting dialog
  final VoidCallback didLogout;

  @override
  State<SettingsAccountView> createState() => _SettingsAccountViewState();
}

class _SettingsAccountViewState extends State<SettingsAccountView> {
  late String userName = widget.userProfile.name;
  bool _hasFirebaseSession = false;

  @override
  void initState() {
    super.initState();
    _checkFirebaseSession();
  }

  Future<void> _checkFirebaseSession() async {
    final auth = getIt<AuthService>();
    if (auth is FirebaseAuthService) {
      final session = await auth.readSavedSession();
      if (mounted) {
        setState(() => _hasFirebaseSession = session != null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFirebaseService = getIt<AuthService>() is FirebaseAuthService;
    return BlocProvider<SettingsUserViewBloc>(
      create: (context) =>
          getIt<SettingsUserViewBloc>(param1: widget.userProfile)
            ..add(const SettingsUserEvent.initial()),
      child: BlocBuilder<SettingsUserViewBloc, SettingsUserState>(
        builder: (context, state) {
          return SettingsBody(
            title: LocaleKeys.newSettings_myAccount_title.tr(),
            children: [
              // user profile
              SettingsCategory(
                title: LocaleKeys.newSettings_myAccount_myProfile.tr(),
                children: [
                  AccountUserProfile(
                    name: userName,
                    iconUrl: state.userProfile.iconUrl,
                    onSave: (newName) {
                      // Pseudo change the name to update the UI before the backend
                      // processes the request. This is to give the user a sense of
                      // immediate feedback, and avoid UI flickering.
                      setState(() => userName = newName);
                      context
                          .read<SettingsUserViewBloc>()
                          .add(SettingsUserEvent.updateUserName(name: newName));
                    },
                  ),
                ],
              ),

              // user email
              // Only show email if the user is authenticated and not using local auth
              if (isAuthEnabled &&
                  state.userProfile.userAuthType != AuthTypePB.Local) ...[
                SettingsCategory(
                  title: LocaleKeys.newSettings_myAccount_myAccount.tr(),
                  children: [
                    SettingsEmailSection(
                      userProfile: state.userProfile,
                    ),
                    ChangePasswordSection(
                      userProfile: state.userProfile,
                    ),
                    AccountSignInOutSection(
                      userProfile: state.userProfile,
                      onAction:
                          state.userProfile.userAuthType == AuthTypePB.Local
                              ? widget.didLogin
                              : widget.didLogout,
                      signIn:
                          state.userProfile.userAuthType == AuthTypePB.Local,
                    ),
                  ],
                ),
              ],

              if ((isAuthEnabled || isFirebaseService) &&
                  state.userProfile.userAuthType == AuthTypePB.Local) ...[
                SettingsCategory(
                  title: (currentCloudType().isFirebase || isFirebaseService)
                      ? 'Account & Security'
                      : LocaleKeys.settings_accountPage_login_title.tr(),
                  children: [
                    if (currentCloudType().isFirebase || isFirebaseService) ...[
                      NotelyAccountSecuritySection(
                        onAuthStateChanged: () {
                          _checkFirebaseSession();
                          if (mounted) setState(() {});
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    AccountSignInOutSection(
                      userProfile: state.userProfile,
                      onAction: _hasFirebaseSession
                          ? widget.didLogout
                          : widget.didLogin,
                      signIn: !_hasFirebaseSession,
                    ),
                  ],
                ),
              ],

              // App version
              SettingsCategory(
                title: LocaleKeys.newSettings_myAccount_aboutAppFlowy.tr(),
                children: const [
                  SettingsAppVersion(),
                ],
              ),

              // user deletion
              if (widget.userProfile.userAuthType == AuthTypePB.Server)
                const AccountDeletionButton(),
            ],
          );
        },
      ),
    );
  }
}
