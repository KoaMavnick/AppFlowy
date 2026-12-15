import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:http/http.dart' as http;

enum AccessApprovalStatus {
  approved,
  pendingApproval,
  rejected,
  unknownOffline,
}

class AccessCheckResult {
  const AccessCheckResult({
    required this.status,
    this.isAdmin = false,
    this.message = '',
  });

  final AccessApprovalStatus status;
  final bool isAdmin;
  final String message;

  bool get isApproved => status == AccessApprovalStatus.approved;
}

class AccessRequestEntry {
  const AccessRequestEntry({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.status,
    required this.deviceInfo,
    required this.updatedAtMs,
  });

  final String uid;
  final String email;
  final String displayName;
  final String status;
  final String deviceInfo;
  final int updatedAtMs;
}

class ApprovedUserEntry {
  const ApprovedUserEntry({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.approved,
    required this.updatedAtMs,
  });

  final String uid;
  final String email;
  final String displayName;
  final bool approved;
  final int updatedAtMs;
}

/// Enforces owner-verified access control via Firestore REST API (`/app_admins`,
/// `/approved_users`, and `/access_requests`), matching `firestore.rules`.
class NotelyAccessApprovalService {
  NotelyAccessApprovalService({
    http.Client? client,
    String? projectId,
  })  : _client = client ?? http.Client(),
        _projectId = projectId ?? FirebaseConfig.projectId;

  final http.Client _client;
  final String _projectId;

  static const Duration _timeout = Duration(seconds: 15);
  static const String bootstrapOwnerUid = 'w0AqViQTg7RzZ2fOJDI7L6AZzM03';
  static const String approvalRequiredPrefix = 'APPROVAL_REQUIRED: ';

  String get _docsBase =>
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents';

  bool isBootstrapOwner(String uid) => uid == bootstrapOwnerUid;

  /// Checks whether [uid] is the Owner/Admin or explicitly approved in
  /// `/approved_users/{uid}`. If not yet approved, submits/updates a pending
  /// entry in `/access_requests/{uid}` and returns [AccessApprovalStatus.pendingApproval].
  Future<AccessCheckResult> verifyOrRequestAccess({
    required String uid,
    required String idToken,
    String email = '',
    String displayName = '',
    bool submitRequestIfUnapproved = true,
  }) async {
    if (uid.isEmpty || idToken.isEmpty) {
      return const AccessCheckResult(
        status: AccessApprovalStatus.pendingApproval,
        message: 'Authentication required before checking access approval.',
      );
    }

    if (isBootstrapOwner(uid)) {
      return const AccessCheckResult(
        status: AccessApprovalStatus.approved,
        isAdmin: true,
        message: 'Verified workspace owner.',
      );
    }

    try {
      final adminRes = await _getDoc('app_admins/$uid', idToken);
      if (adminRes != null) {
        return const AccessCheckResult(
          status: AccessApprovalStatus.approved,
          isAdmin: true,
          message: 'Verified administrator.',
        );
      }

      final approvedDoc = await _getDoc('approved_users/$uid', idToken);
      final isApproved =
          _boolField(approvedDoc, 'approved') == true;
      if (isApproved) {
        return const AccessCheckResult(
          status: AccessApprovalStatus.approved,
          message: 'Account verified by owner.',
        );
      }

      final existingReq = await _getDoc('access_requests/$uid', idToken);
      final reqStatus = _stringField(existingReq, 'status');
      if (reqStatus == 'rejected') {
        return AccessCheckResult(
          status: AccessApprovalStatus.rejected,
          message:
              '${approvalRequiredPrefix}Access for ${email.isNotEmpty ? email : uid} was declined by the Notely owner.',
        );
      }

      if (submitRequestIfUnapproved) {
        await _submitAccessRequest(
          uid: uid,
          idToken: idToken,
          email: email,
          displayName: displayName,
          keepRequestedAt: _intField(existingReq, 'requestedAt'),
        );
      }

      return AccessCheckResult(
        status: AccessApprovalStatus.pendingApproval,
        message:
            '${approvalRequiredPrefix}Owner verification is required for ${email.isNotEmpty ? email : uid}. Your access request was sent to the owner for approval.',
      );
    } on SocketException catch (e) {
      return AccessCheckResult(
        status: AccessApprovalStatus.unknownOffline,
        message: 'Network error while verifying approval: ${e.message}',
      );
    } on TimeoutException {
      return const AccessCheckResult(
        status: AccessApprovalStatus.unknownOffline,
        message: 'Verification request timed out after 15s.',
      );
    } catch (e) {
      return AccessCheckResult(
        status: AccessApprovalStatus.unknownOffline,
        message: 'Could not verify approval: $e',
      );
    }
  }

  Future<bool> isOwnerAdmin({
    required String uid,
    required String idToken,
  }) async {
    if (isBootstrapOwner(uid)) return true;
    if (uid.isEmpty || idToken.isEmpty) return false;
    try {
      final doc = await _getDoc('app_admins/$uid', idToken);
      return doc != null;
    } catch (_) {
      return false;
    }
  }

  Future<List<AccessRequestEntry>> listAccessRequests(String idToken) async {
    final res = await _client
        .get(
          Uri.parse('$_docsBase/access_requests?pageSize=100'),
          headers: {'Authorization': 'Bearer $idToken'},
        )
        .timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('HTTP ${res.statusCode}: ${res.body}');
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final docs = (decoded['documents'] as List?) ?? const [];
    final entries = <AccessRequestEntry>[];
    for (final raw in docs) {
      final doc = raw as Map<String, dynamic>;
      final uid = _stringField(doc, 'uid').isNotEmpty
          ? _stringField(doc, 'uid')
          : _docId(doc);
      entries.add(
        AccessRequestEntry(
          uid: uid,
          email: _stringField(doc, 'email'),
          displayName: _stringField(doc, 'displayName'),
          status: _stringField(doc, 'status', fallback: 'pending'),
          deviceInfo: _stringField(doc, 'deviceInfo'),
          updatedAtMs: _intField(doc, 'updatedAt') ?? 0,
        ),
      );
    }
    entries.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return entries;
  }

  Future<List<ApprovedUserEntry>> listApprovedUsers(String idToken) async {
    final res = await _client
        .get(
          Uri.parse('$_docsBase/approved_users?pageSize=100'),
          headers: {'Authorization': 'Bearer $idToken'},
        )
        .timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('HTTP ${res.statusCode}: ${res.body}');
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final docs = (decoded['documents'] as List?) ?? const [];
    final entries = <ApprovedUserEntry>[];
    for (final raw in docs) {
      final doc = raw as Map<String, dynamic>;
      final uid = _stringField(doc, 'uid').isNotEmpty
          ? _stringField(doc, 'uid')
          : _docId(doc);
      entries.add(
        ApprovedUserEntry(
          uid: uid,
          email: _stringField(doc, 'email'),
          displayName: _stringField(doc, 'displayName'),
          approved: _boolField(doc, 'approved') ?? false,
          updatedAtMs: _intField(doc, 'updatedAt') ?? 0,
        ),
      );
    }
    entries.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return entries;
  }

  Future<void> approveUser({
    required String ownerUid,
    required String ownerIdToken,
    required AccessRequestEntry request,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final approvedFields = <String, dynamic>{
      'uid': {'stringValue': request.uid},
      'approved': {'booleanValue': true},
      'approvedBy': {'stringValue': ownerUid},
      'approvedAt': {'integerValue': '$now'},
      'updatedAt': {'integerValue': '$now'},
      if (request.email.isNotEmpty) 'email': {'stringValue': request.email},
      if (request.displayName.isNotEmpty)
        'displayName': {'stringValue': request.displayName},
    };
    await _patchDoc(
      'approved_users/${request.uid}',
      ownerIdToken,
      approvedFields,
    );

    final requestFields = <String, dynamic>{
      'uid': {'stringValue': request.uid},
      'status': {'stringValue': 'approved'},
      'updatedAt': {'integerValue': '$now'},
      if (request.email.isNotEmpty) 'email': {'stringValue': request.email},
      if (request.displayName.isNotEmpty)
        'displayName': {'stringValue': request.displayName},
      if (request.deviceInfo.isNotEmpty)
        'deviceInfo': {'stringValue': request.deviceInfo},
    };
    await _patchDoc(
      'access_requests/${request.uid}',
      ownerIdToken,
      requestFields,
    );
  }

  Future<void> rejectOrRevokeUser({
    required String ownerIdToken,
    required String targetUid,
    String email = '',
    String displayName = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // Remove / invalidate approved_users/{targetUid}
    await _client
        .delete(
          Uri.parse('$_docsBase/approved_users/$targetUid'),
          headers: {'Authorization': 'Bearer $ownerIdToken'},
        )
        .timeout(_timeout);

    final requestFields = <String, dynamic>{
      'uid': {'stringValue': targetUid},
      'status': {'stringValue': 'rejected'},
      'updatedAt': {'integerValue': '$now'},
      if (email.isNotEmpty) 'email': {'stringValue': email},
      if (displayName.isNotEmpty)
        'displayName': {'stringValue': displayName},
    };
    await _patchDoc('access_requests/$targetUid', ownerIdToken, requestFields);
  }

  Future<void> _submitAccessRequest({
    required String uid,
    required String idToken,
    required String email,
    required String displayName,
    int? keepRequestedAt,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final fields = <String, dynamic>{
      'uid': {'stringValue': uid},
      'status': {'stringValue': 'pending'},
      'deviceInfo': {'stringValue': Platform.operatingSystem},
      'requestedAt': {'integerValue': '${keepRequestedAt ?? now}'},
      'updatedAt': {'integerValue': '$now'},
      if (email.isNotEmpty) 'email': {'stringValue': email},
      if (displayName.isNotEmpty)
        'displayName': {'stringValue': displayName},
    };
    await _patchDoc('access_requests/$uid', idToken, fields);
  }

  Future<Map<String, dynamic>?> _getDoc(String relPath, String idToken) async {
    final res = await _client
        .get(
          Uri.parse('$_docsBase/$relPath'),
          headers: {'Authorization': 'Bearer $idToken'},
        )
        .timeout(_timeout);
    if (res.statusCode == 404 || res.statusCode == 403) {
      return null;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('HTTP ${res.statusCode}: ${res.body}');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<void> _patchDoc(
    String relPath,
    String idToken,
    Map<String, dynamic> fields,
  ) async {
    final res = await _client
        .patch(
          Uri.parse('$_docsBase/$relPath'),
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'fields': fields}),
        )
        .timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('HTTP ${res.statusCode}: ${res.body}');
    }
  }

  String _docId(Map<String, dynamic> doc) {
    final name = (doc['name'] ?? '').toString();
    return name.contains('/') ? name.split('/').last : name;
  }

  String _stringField(
    Map<String, dynamic>? doc,
    String key, {
    String fallback = '',
  }) {
    final fields = doc?['fields'] as Map<String, dynamic>?;
    final entry = fields?[key] as Map<String, dynamic>?;
    return (entry?['stringValue'] ?? fallback).toString();
  }

  bool? _boolField(Map<String, dynamic>? doc, String key) {
    final fields = doc?['fields'] as Map<String, dynamic>?;
    final entry = fields?[key] as Map<String, dynamic>?;
    final val = entry?['booleanValue'];
    return val is bool ? val : null;
  }

  int? _intField(Map<String, dynamic>? doc, String key) {
    final fields = doc?['fields'] as Map<String, dynamic>?;
    final entry = fields?[key] as Map<String, dynamic>?;
    final raw = entry?['integerValue'];
    return raw == null ? null : int.tryParse(raw.toString());
  }
}
