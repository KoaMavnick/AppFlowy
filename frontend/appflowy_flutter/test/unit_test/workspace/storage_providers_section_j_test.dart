import 'dart:io';
import 'dart:typed_data';

import 'package:appflowy/plugins/storage_providers/media_storage_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('LocalMediaStorageProvider uploads, reads & deletes bytes offline', () async {
    final tmp = await Directory.systemTemp.createTemp('notely_media_test');
    final provider = LocalMediaStorageProvider(rootDirOverride: tmp);
    final payload = Uint8List.fromList([10, 20, 30, 40]);

    final res = await provider.uploadBytes(
      objectPath: 'attachments/hello.bin',
      bytes: payload,
    );
    expect(res.provider, MediaStorageProviderKind.local);
    expect(await provider.downloadBytes('attachments/hello.bin'), payload);

    await provider.deleteObject('attachments/hello.bin');
    expect(await provider.downloadBytes('attachments/hello.bin'), isNull);
    await tmp.delete(recursive: true);
  });

  test('Firebase & S3 SigV4 providers build valid endpoints and signed headers', () async {
    expect(
      FirebaseMediaStorageProvider.buildUploadUri(
        'notely-9b175.firebasestorage.app',
        'notes/a.png',
      ).toString(),
      'https://firebasestorage.googleapis.com/v0/b/notely-9b175.firebasestorage.app/o?uploadType=media&name=notes%2Fa.png',
    );

    final headers = S3CompatibleMediaStorageProvider.buildSigV4Headers(
      method: 'PUT',
      uri: Uri.parse('https://example.r2.cloudflarestorage.com/my-bucket/test.txt'),
      region: 'auto',
      accessKeyId: 'AKIAEXAMPLE',
      secretAccessKey: 'SECRETEXAMPLE',
      payloadBytes: Uint8List.fromList([1, 2, 3]),
      nowUtc: DateTime.utc(2026, 6, 15, 12),
    );
    expect(headers['x-amz-date'], '20260615T120000Z');
    expect(headers['Authorization'], startsWith('AWS4-HMAC-SHA256 Credential=AKIAEXAMPLE/20260615/auto/s3/aws4_request'));

    await MediaStorageManager.instance.saveConfig(
      const MediaStorageConfig(
        kind: MediaStorageProviderKind.firebaseStorage,
      ),
    );
    final loaded = await MediaStorageManager.instance.activeProvider();
    expect(loaded.kind, MediaStorageProviderKind.firebaseStorage);
    expect(
      () => const GoogleDriveMediaStorageStub().downloadBytes('x'),
      throwsUnimplementedError,
    );
  });
}
