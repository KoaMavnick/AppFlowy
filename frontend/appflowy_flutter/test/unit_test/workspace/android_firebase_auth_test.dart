import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy/user/application/auth/firebase_auth_rest_client.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/user/application/auth/notely_access_approval_service.dart';
import 'package:appflowy/user/presentation/screens/sign_in_screen/widgets/notely_auth_ui_widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Google Sign-In exception classifier separates cancel, network, and dev config', () {
    final cancelled = FirebaseAuthRestClient.classifyGoogleSignInException(
      PlatformException(code: 'sign_in_canceled', message: '12501'),
    );
    expect(cancelled.kind, AuthFailureKind.cancelled);

    final net = FirebaseAuthRestClient.classifyGoogleSignInException(
      TimeoutException('timeout'),
    );
    expect(net.kind, AuthFailureKind.network);

    final sock = FirebaseAuthRestClient.classifyGoogleSignInException(
      const SocketException('offline'),
    );
    expect(sock.kind, AuthFailureKind.network);

    final dev10 = FirebaseAuthRestClient.classifyGoogleSignInException(
      PlatformException(
        code: 'sign_in_failed',
        message: 'com.google.android.gms.common.api.ApiException: 10:',
      ),
    );
    expect(dev10.kind, AuthFailureKind.developerConfig);
    expect(dev10.message, contains('io.notely.app'));

    final dev12500 = FirebaseAuthRestClient.classifyGoogleSignInException(
      PlatformException(code: 'sign_in_failed', message: 'ApiException: 12500'),
    );
    expect(dev12500.kind, AuthFailureKind.developerConfig);
  });

  test('FirebaseAuthRestClient handles signIn, link/unlink guard & email link parsing', () async {
    String? lastPath;
    final mockClient = MockClient((req) async {
      lastPath = req.url.path;
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      if (req.url.path.endsWith('accounts:signInWithPassword')) {
        if (body['password'] == 'wrong') {
          return http.Response(
            jsonEncode({
              'error': {'message': 'INVALID_LOGIN_CREDENTIALS'},
            }),
            400,
          );
        }
        return http.Response(
          jsonEncode({
            'localId': 'uid_1',
            'idToken': 'id_tok',
            'refreshToken': 'ref_tok',
            'expiresIn': '3600',
            'email': body['email'],
          }),
          200,
        );
      }
      if (req.url.path.endsWith('accounts:lookup')) {
        return http.Response(
          jsonEncode({
            'users': [
              {
                'localId': 'uid_1',
                'email': 'writer@notely.app',
                'emailVerified': true,
                'providerUserInfo': [
                  {'providerId': 'password'},
                ],
              },
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final client = FirebaseAuthRestClient(httpClient: mockClient);

    await expectLater(
      client.signInWithPassword(email: 'writer@notely.app', password: 'wrong'),
      throwsA(
        isA<NotelyAuthException>().having(
          (e) => e.kind,
          'kind',
          AuthFailureKind.invalidCredentials,
        ),
      ),
    );

    final ok = await client.signInWithPassword(
      email: 'writer@notely.app',
      password: 'secret',
    );
    expect(ok.uid, 'uid_1');
    expect(ok.refreshToken, 'ref_tok');
    expect(lastPath, contains('accounts:signInWithPassword'));

    // Guard unlinking the last provider
    await expectLater(
      client.unlinkProvider(idToken: 'id_tok', providerId: 'password'),
      throwsA(
        isA<NotelyAuthException>().having(
          (e) => e.rawCode,
          'rawCode',
          'LAST_PROVIDER_PROTECTED',
        ),
      ),
    );

    expect(
      FirebaseAuthService.extractOobCode(
        'https://notely-9b175.firebaseapp.com/__/auth/action?mode=signIn&oobCode=ABC_123',
      ),
      'ABC_123',
    );
  });

  test('Startup auth policy defaults to non-blocking offline mode', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await NotelyAuthStartupPolicy.shouldShowSignInScreenOnBoot(), false);

    await NotelyAuthStartupPolicy.markExplicitSignInRequested(true);
    expect(await NotelyAuthStartupPolicy.shouldShowSignInScreenOnBoot(), true);

    await NotelyAuthStartupPolicy.markExplicitSignInRequested(false);
    expect(await NotelyAuthStartupPolicy.shouldShowSignInScreenOnBoot(), false);
  });

  test('NotelyAccessApprovalService enforces owner gate and submits pending request', () async {
    final writes = <String, Map<String, dynamic>>{};
    final approvedUsers = <String, bool>{};

    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (req.method == 'GET') {
        if (path.endsWith('/approved_users/user_ok')) {
          return http.Response(
            jsonEncode({
              'fields': {
                'uid': {'stringValue': 'user_ok'},
                'approved': {'booleanValue': true},
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }
      if (req.method == 'PATCH') {
        final decoded = jsonDecode(req.body) as Map<String, dynamic>;
        writes[path] = decoded;
        if (path.contains('/approved_users/')) {
          approvedUsers[path.split('/').last] =
              decoded['fields']['approved']['booleanValue'] as bool;
        }
        return http.Response('{}', 200);
      }
      if (req.method == 'DELETE') {
        approvedUsers.remove(path.split('/').last);
        return http.Response('{}', 200);
      }
      return http.Response('{}', 404);
    });

    final service = NotelyAccessApprovalService(
      client: mockClient,
      projectId: 'notely-9b175',
    );

    final ownerRes = await service.verifyOrRequestAccess(
      uid: NotelyAccessApprovalService.bootstrapOwnerUid,
      idToken: 'tok',
    );
    expect(ownerRes.status, AccessApprovalStatus.approved);
    expect(ownerRes.isAdmin, true);

    final pendingRes = await service.verifyOrRequestAccess(
      uid: 'new_user_1',
      idToken: 'tok',
      email: 'guest@example.com',
      displayName: 'Guest',
    );
    expect(pendingRes.status, AccessApprovalStatus.pendingApproval);
    expect(writes.keys.any((k) => k.endsWith('/access_requests/new_user_1')), true);

    final approvedRes = await service.verifyOrRequestAccess(
      uid: 'user_ok',
      idToken: 'tok',
    );
    expect(approvedRes.status, AccessApprovalStatus.approved);
    expect(approvedRes.isAdmin, false);

    await service.approveUser(
      ownerUid: NotelyAccessApprovalService.bootstrapOwnerUid,
      ownerIdToken: 'owner_tok',
      request: const AccessRequestEntry(
        uid: 'new_user_1',
        email: 'guest@example.com',
        displayName: 'Guest',
        status: 'pending',
        deviceInfo: 'android',
        updatedAtMs: 100,
      ),
    );
    expect(approvedUsers['new_user_1'], true);

    await service.rejectOrRevokeUser(
      ownerIdToken: 'owner_tok',
      targetUid: 'new_user_1',
      email: 'guest@example.com',
    );
    expect(approvedUsers.containsKey('new_user_1'), false);
  });

  test('NotelyCloudExtrasSync merges writing projects across devices by latest doc activity', () {
    final localRaw = jsonEncode([
      {
        'id': 'proj_linux',
        'title': 'Novel Draft',
        'type': 'novel',
        'lastWrittenDate': '2026-12-15',
      },
      {
        'id': 'proj_shared',
        'title': 'Shared Old',
        'type': 'screenplay',
        'documents': [
          {'id': 'd1', 'title': 'Scene 1', 'updatedAtIso': '2026-12-15T05:00:00Z'},
        ],
      },
    ]);
    final remoteRaw = jsonEncode([
      {
        'id': 'proj_android',
        'title': 'Phone Ideas',
        'type': 'novel',
        'lastWrittenDate': '2026-12-15',
      },
      {
        'id': 'proj_shared',
        'title': 'Shared Newer From Android',
        'type': 'screenplay',
        'documents': [
          {'id': 'd1', 'title': 'Scene 1', 'updatedAtIso': '2026-12-15T06:10:00Z'},
        ],
      },
    ]);

    final merged = NotelyCloudExtrasSync.mergeProjectsJson(
      localRaw: localRaw,
      remoteRaw: remoteRaw,
    );
    expect(merged, isNotNull);
    final decoded = jsonDecode(merged!) as List<dynamic>;
    final byId = {
      for (final item in decoded.cast<Map<String, dynamic>>()) item['id']: item,
    };
    expect(byId.keys, containsAll(['proj_linux', 'proj_android', 'proj_shared']));
    expect(byId['proj_shared']!['title'], 'Shared Newer From Android');
  });

  test('NotelyCloudExtrasSync uses valid non-reserved Firestore collab ID', () {
    final id = NotelyCloudExtrasSync.collabDocumentId;
    expect(id.isNotEmpty, isTrue);
    expect(RegExp(r'^__.*__$').hasMatch(id), isFalse);
  });

  test('Desktop Google loopback HTML avoids broken auto-redirect and posts to /callback', () {
    final html = FirebaseAuthService.buildDesktopGoogleSignInHtml(43210);
    expect(html, contains("fetch('/callback'"));
    expect(html, contains('getIdToken(true)'));
    expect(html, contains("prompt: 'select_account'"));
    expect(html, contains('Your browser blocked the automatic popup'));
    // Ensure popup-blocked does not silently auto-call signInWithRedirect inside startSignIn.
    final startFn = html.split('async function startSignIn(manualClick)').last.split('async function startRedirectSignIn').first;
    expect(startFn, isNot(contains('signInWithRedirect')));
  });
}
