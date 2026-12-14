import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/ai_byok/secure_key_store.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MediaStorageProviderKind {
  local('local', 'Local Filesystem (Default, Offline)'),
  firebaseStorage('firebase', 'Firebase Storage (notely-9b175)'),
  s3Compatible('s3', 'S3-Compatible (R2 / Backblaze B2 / MinIO)'),
  googleDriveStub('gdrive', 'Google Drive (Planned Extension Interface)');

  const MediaStorageProviderKind(this.id, this.label);
  final String id;
  final String label;

  static MediaStorageProviderKind fromId(String? raw) {
    return MediaStorageProviderKind.values.firstWhere(
      (k) => k.id == raw,
      orElse: () => MediaStorageProviderKind.local,
    );
  }
}

class MediaUploadResult {
  const MediaUploadResult({
    required this.objectKey,
    required this.uri,
    required this.provider,
  });

  final String objectKey;
  final String uri;
  final MediaStorageProviderKind provider;
}

class MediaStorageConfig {
  const MediaStorageConfig({
    this.kind = MediaStorageProviderKind.local,
    this.firebaseBucket = FirebaseConfig.storageBucket,
    this.s3Endpoint = '',
    this.s3Region = 'auto',
    this.s3Bucket = '',
  });

  factory MediaStorageConfig.fromJson(Map<String, dynamic> json) =>
      MediaStorageConfig(
        kind: MediaStorageProviderKind.fromId(json['kind']?.toString()),
        firebaseBucket: json['firebaseBucket']?.toString().isNotEmpty == true
            ? json['firebaseBucket'].toString()
            : FirebaseConfig.storageBucket,
        s3Endpoint: json['s3Endpoint']?.toString() ?? '',
        s3Region: json['s3Region']?.toString().isNotEmpty == true
            ? json['s3Region'].toString()
            : 'auto',
        s3Bucket: json['s3Bucket']?.toString() ?? '',
      );

  final MediaStorageProviderKind kind;
  final String firebaseBucket;
  final String s3Endpoint;
  final String s3Region;
  final String s3Bucket;

  MediaStorageConfig copyWith({
    MediaStorageProviderKind? kind,
    String? firebaseBucket,
    String? s3Endpoint,
    String? s3Region,
    String? s3Bucket,
  }) =>
      MediaStorageConfig(
        kind: kind ?? this.kind,
        firebaseBucket: firebaseBucket ?? this.firebaseBucket,
        s3Endpoint: s3Endpoint ?? this.s3Endpoint,
        s3Region: s3Region ?? this.s3Region,
        s3Bucket: s3Bucket ?? this.s3Bucket,
      );

  Map<String, dynamic> toJson() => {
        'kind': kind.id,
        'firebaseBucket': firebaseBucket,
        's3Endpoint': s3Endpoint,
        's3Region': s3Region,
        's3Bucket': s3Bucket,
      };
}

/// Pluggable provider interface so Local, Firebase Storage, S3-compatible
/// buckets (R2/B2/MinIO), or future Google Drive adapters share one API.
abstract class MediaStorageProvider {
  MediaStorageProviderKind get kind;

  Future<MediaUploadResult> uploadBytes({
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  });

  Future<Uint8List?> downloadBytes(String objectPath);

  Future<void> deleteObject(String objectPath);
}

class LocalMediaStorageProvider implements MediaStorageProvider {
  LocalMediaStorageProvider({this.rootDirOverride});

  final Directory? rootDirOverride;

  @override
  MediaStorageProviderKind get kind => MediaStorageProviderKind.local;

  Future<Directory> _mediaDir() async {
    final base = rootDirOverride ?? await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/notely_media');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _sanitizeRel(String raw) =>
      raw.replaceAll('..', '_').replaceAll(RegExp('^/+'), '');

  @override
  Future<MediaUploadResult> uploadBytes({
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) async {
    final dir = await _mediaDir();
    final clean = _sanitizeRel(objectPath);
    final file = File('${dir.path}/$clean');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return MediaUploadResult(
      objectKey: clean,
      uri: file.uri.toString(),
      provider: kind,
    );
  }

  @override
  Future<Uint8List?> downloadBytes(String objectPath) async {
    final dir = await _mediaDir();
    final file = File('${dir.path}/${_sanitizeRel(objectPath)}');
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> deleteObject(String objectPath) async {
    final dir = await _mediaDir();
    final file = File('${dir.path}/${_sanitizeRel(objectPath)}');
    if (await file.exists()) await file.delete();
  }
}

/// Fully wired Firebase Storage REST API v0 provider using
/// `FirebaseConfig.storageBucket` and optional user Firebase ID token from
/// [OsSecureKeyStore].
class FirebaseMediaStorageProvider implements MediaStorageProvider {
  const FirebaseMediaStorageProvider({
    this.bucket = FirebaseConfig.storageBucket,
    this.authTokenLoader,
  });

  final String bucket;
  final Future<String?> Function()? authTokenLoader;

  @override
  MediaStorageProviderKind get kind => MediaStorageProviderKind.firebaseStorage;

  static Uri buildUploadUri(String bucket, String objectPath) {
    final encoded = Uri.encodeQueryComponent(objectPath);
    return Uri.parse(
      'https://firebasestorage.googleapis.com/v0/b/$bucket/o?uploadType=media&name=$encoded',
    );
  }

  static Uri buildDownloadUri(String bucket, String objectPath) {
    final encoded = Uri.encodeComponent(objectPath);
    return Uri.parse(
      'https://firebasestorage.googleapis.com/v0/b/$bucket/o/$encoded?alt=media',
    );
  }

  static Uri buildObjectUri(String bucket, String objectPath) {
    final encoded = Uri.encodeComponent(objectPath);
    return Uri.parse(
      'https://firebasestorage.googleapis.com/v0/b/$bucket/o/$encoded',
    );
  }

  Future<String?> _token() async {
    if (authTokenLoader != null) return authTokenLoader!();
    return OsSecureKeyStore.instance.getSecret('firebase_id_token');
  }

  @override
  Future<MediaUploadResult> uploadBytes({
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(buildUploadUri(bucket, objectPath));
      req.headers.set('Content-Type', contentType);
      final token = await _token();
      if (token != null && token.isNotEmpty) {
        req.headers.set('Authorization', 'Firebase $token');
      }
      req.add(bytes);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Firebase Storage HTTP ${res.statusCode}: $body');
      }
      return MediaUploadResult(
        objectKey: objectPath,
        uri: buildDownloadUri(bucket, objectPath).toString(),
        provider: kind,
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<Uint8List?> downloadBytes(String objectPath) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(buildDownloadUri(bucket, objectPath));
      final token = await _token();
      if (token != null && token.isNotEmpty) {
        req.headers.set('Authorization', 'Firebase $token');
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 404) return null;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Firebase Storage download HTTP ${res.statusCode}');
      }
      return consolidateHttpClientResponseBytes(res);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> deleteObject(String objectPath) async {
    final client = HttpClient();
    try {
      final req = await client.deleteUrl(buildObjectUri(bucket, objectPath));
      final token = await _token();
      if (token != null && token.isNotEmpty) {
        req.headers.set('Authorization', 'Firebase $token');
      }
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode >= 300 && res.statusCode != 404) {
        throw HttpException('Firebase Storage delete HTTP ${res.statusCode}');
      }
    } finally {
      client.close(force: true);
    }
  }
}

/// S3-compatible provider supporting AWS SigV4 signing (Cloudflare R2,
/// Backblaze B2, MinIO).
class S3CompatibleMediaStorageProvider implements MediaStorageProvider {
  const S3CompatibleMediaStorageProvider({
    required this.endpoint,
    required this.region,
    required this.bucket,
    required this.accessKeyId,
    required this.secretAccessKey,
  });

  final String endpoint;
  final String region;
  final String bucket;
  final String accessKeyId;
  final String secretAccessKey;

  @override
  MediaStorageProviderKind get kind => MediaStorageProviderKind.s3Compatible;

  Uri _objectUri(String objectPath) {
    final cleanBase = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanObj = objectPath.replaceAll(RegExp('^/+'), '');
    return Uri.parse('$cleanBase/$bucket/$cleanObj');
  }

  static String _hexSha256(List<int> data) =>
      sha256.convert(data).toString();

  static List<int> _hmac(List<int> key, List<int> msg) =>
      Hmac(sha256, key).convert(msg).bytes;

  static String _hexHmac(List<int> key, String msg) =>
      Hmac(sha256, key).convert(utf8.encode(msg)).toString();

  static Map<String, String> buildSigV4Headers({
    required String method,
    required Uri uri,
    required String region,
    required String accessKeyId,
    required String secretAccessKey,
    required Uint8List payloadBytes,
    DateTime? nowUtc,
  }) {
    final dt = (nowUtc ?? DateTime.now()).toUtc();
    final dateStamp =
        '${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}';
    final amzDate =
        '${dateStamp}T${dt.hour.toString().padLeft(2, '0')}${dt.minute.toString().padLeft(2, '0')}${dt.second.toString().padLeft(2, '0')}Z';
    final payloadHash = _hexSha256(payloadBytes);
    final hostHeader =
        uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;

    final canonicalHeaders =
        'host:$hostHeader\nx-amz-content-sha256:$payloadHash\nx-amz-date:$amzDate\n';
    const signedHeaders = 'host;x-amz-content-sha256;x-amz-date';
    final canonicalRequest = [
      method,
      uri.path,
      uri.query,
      canonicalHeaders,
      signedHeaders,
      payloadHash,
    ].join('\n');

    final credentialScope = '$dateStamp/$region/s3/aws4_request';
    final stringToSign = [
      'AWS4-HMAC-SHA256',
      amzDate,
      credentialScope,
      _hexSha256(utf8.encode(canonicalRequest)),
    ].join('\n');

    final kDate = _hmac(utf8.encode('AWS4$secretAccessKey'), utf8.encode(dateStamp));
    final kRegion = _hmac(kDate, utf8.encode(region));
    final kService = _hmac(kRegion, utf8.encode('s3'));
    final kSigning = _hmac(kService, utf8.encode('aws4_request'));
    final signature = _hexHmac(kSigning, stringToSign);

    return {
      'Host': hostHeader,
      'x-amz-date': amzDate,
      'x-amz-content-sha256': payloadHash,
      'Authorization':
          'AWS4-HMAC-SHA256 Credential=$accessKeyId/$credentialScope, SignedHeaders=$signedHeaders, Signature=$signature',
    };
  }

  void _ensureConfigured() {
    if (endpoint.trim().isEmpty ||
        bucket.trim().isEmpty ||
        accessKeyId.trim().isEmpty ||
        secretAccessKey.trim().isEmpty) {
      throw StateError('S3-compatible endpoint, bucket, and keys are required.');
    }
  }

  @override
  Future<MediaUploadResult> uploadBytes({
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) async {
    _ensureConfigured();
    final uri = _objectUri(objectPath);
    final headers = buildSigV4Headers(
      method: 'PUT',
      uri: uri,
      region: region,
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      payloadBytes: bytes,
    );
    final client = HttpClient();
    try {
      final req = await client.putUrl(uri);
      headers.forEach(req.headers.set);
      req.headers.set('Content-Type', contentType);
      req.add(bytes);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('S3 PUT HTTP ${res.statusCode}');
      }
      return MediaUploadResult(
        objectKey: objectPath,
        uri: uri.toString(),
        provider: kind,
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<Uint8List?> downloadBytes(String objectPath) async {
    _ensureConfigured();
    final uri = _objectUri(objectPath);
    final headers = buildSigV4Headers(
      method: 'GET',
      uri: uri,
      region: region,
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      payloadBytes: Uint8List(0),
    );
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 404) return null;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('S3 GET HTTP ${res.statusCode}');
      }
      return consolidateHttpClientResponseBytes(res);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> deleteObject(String objectPath) async {
    _ensureConfigured();
    final uri = _objectUri(objectPath);
    final headers = buildSigV4Headers(
      method: 'DELETE',
      uri: uri,
      region: region,
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      payloadBytes: Uint8List(0),
    );
    final client = HttpClient();
    try {
      final req = await client.deleteUrl(uri);
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode >= 300 && res.statusCode != 404) {
        throw HttpException('S3 DELETE HTTP ${res.statusCode}');
      }
    } finally {
      client.close(force: true);
    }
  }
}

/// Extensible stub left intentionally unimplemented for future Google Drive
/// OAuth media provider support.
class GoogleDriveMediaStorageStub implements MediaStorageProvider {
  const GoogleDriveMediaStorageStub();

  @override
  MediaStorageProviderKind get kind => MediaStorageProviderKind.googleDriveStub;

  @override
  Future<void> deleteObject(String objectPath) =>
      throw UnimplementedError('Google Drive provider stub — not wired yet.');

  @override
  Future<Uint8List?> downloadBytes(String objectPath) =>
      throw UnimplementedError('Google Drive provider stub — not wired yet.');

  @override
  Future<MediaUploadResult> uploadBytes({
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) =>
      throw UnimplementedError('Google Drive provider stub — not wired yet.');
}

class MediaStorageManager {
  MediaStorageManager._();

  static final MediaStorageManager instance = MediaStorageManager._();

  static const String _configKey = 'notely_media_storage_cfg_v1';
  static const String s3AccessKeySecret = 'storage_s3_access_key';
  static const String s3SecretKeySecret = 'storage_s3_secret_key';

  Future<MediaStorageConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_configKey);
    if (raw == null || raw.isEmpty) return const MediaStorageConfig();
    try {
      return MediaStorageConfig.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const MediaStorageConfig();
    }
  }

  Future<void> saveConfig(MediaStorageConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_configKey, jsonEncode(cfg.toJson()));
  }

  Future<MediaStorageProvider> activeProvider() async {
    final cfg = await loadConfig();
    switch (cfg.kind) {
      case MediaStorageProviderKind.local:
        return LocalMediaStorageProvider();
      case MediaStorageProviderKind.firebaseStorage:
        return FirebaseMediaStorageProvider(bucket: cfg.firebaseBucket);
      case MediaStorageProviderKind.s3Compatible:
        final ak =
            (await OsSecureKeyStore.instance.getSecret(s3AccessKeySecret)) ??
                '';
        final sk =
            (await OsSecureKeyStore.instance.getSecret(s3SecretKeySecret)) ??
                '';
        return S3CompatibleMediaStorageProvider(
          endpoint: cfg.s3Endpoint,
          region: cfg.s3Region,
          bucket: cfg.s3Bucket,
          accessKeyId: ak,
          secretAccessKey: sk,
        );
      case MediaStorageProviderKind.googleDriveStub:
        return const GoogleDriveMediaStorageStub();
    }
  }
}
