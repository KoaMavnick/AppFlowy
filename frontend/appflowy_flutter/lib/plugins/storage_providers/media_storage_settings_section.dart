import 'package:appflowy/plugins/ai_byok/secure_key_store.dart';
import 'package:appflowy/plugins/storage_providers/media_storage_provider.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category.dart';
import 'package:flutter/material.dart';

class NotelyMediaStorageSettingsSection extends StatefulWidget {
  const NotelyMediaStorageSettingsSection({super.key});

  @override
  State<NotelyMediaStorageSettingsSection> createState() =>
      _NotelyMediaStorageSettingsSectionState();
}

class _NotelyMediaStorageSettingsSectionState
    extends State<NotelyMediaStorageSettingsSection> {
  MediaStorageConfig _cfg = const MediaStorageConfig();
  final _fbBucketCtrl = TextEditingController();
  final _s3EndpointCtrl = TextEditingController();
  final _s3RegionCtrl = TextEditingController();
  final _s3BucketCtrl = TextEditingController();
  final _s3AccessCtrl = TextEditingController();
  final _s3SecretCtrl = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _fbBucketCtrl.dispose();
    _s3EndpointCtrl.dispose();
    _s3RegionCtrl.dispose();
    _s3BucketCtrl.dispose();
    _s3AccessCtrl.dispose();
    _s3SecretCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cfg = await MediaStorageManager.instance.loadConfig();
    if (!mounted) return;
    setState(() {
      _cfg = cfg;
      _fbBucketCtrl.text = cfg.firebaseBucket;
      _s3EndpointCtrl.text = cfg.s3Endpoint;
      _s3RegionCtrl.text = cfg.s3Region;
      _s3BucketCtrl.text = cfg.s3Bucket;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final next = _cfg.copyWith(
      firebaseBucket: _fbBucketCtrl.text.trim().isEmpty
          ? _cfg.firebaseBucket
          : _fbBucketCtrl.text.trim(),
      s3Endpoint: _s3EndpointCtrl.text.trim(),
      s3Region: _s3RegionCtrl.text.trim().isEmpty
          ? 'auto'
          : _s3RegionCtrl.text.trim(),
      s3Bucket: _s3BucketCtrl.text.trim(),
    );
    await MediaStorageManager.instance.saveConfig(next);
    if (_s3AccessCtrl.text.trim().isNotEmpty) {
      await OsSecureKeyStore.instance.setSecret(
        MediaStorageManager.s3AccessKeySecret,
        _s3AccessCtrl.text.trim(),
      );
      _s3AccessCtrl.clear();
    }
    if (_s3SecretCtrl.text.trim().isNotEmpty) {
      await OsSecureKeyStore.instance.setSecret(
        MediaStorageManager.s3SecretKeySecret,
        _s3SecretCtrl.text.trim(),
      );
      _s3SecretCtrl.clear();
    }
    if (mounted) {
      setState(() => _cfg = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Media storage provider saved: ${next.kind.label}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    return SettingsCategory(
      title: 'Media & Attachment Storage Provider',
      description:
          'Choose where uploaded media and file attachments live. Local filesystem is the offline default.',
      children: [
        DropdownButtonFormField<MediaStorageProviderKind>(
          // ignore: deprecated_member_use
          value: _cfg.kind,
          decoration: const InputDecoration(
            labelText: 'Storage Provider',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: MediaStorageProviderKind.values
              .map(
                (k) => DropdownMenuItem(value: k, child: Text(k.label)),
              )
              .toList(),
          onChanged: (k) {
            if (k != null) setState(() => _cfg = _cfg.copyWith(kind: k));
          },
        ),
        if (_cfg.kind == MediaStorageProviderKind.firebaseStorage) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _fbBucketCtrl,
            decoration: const InputDecoration(
              labelText: 'Firebase Storage Bucket',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ],
        if (_cfg.kind == MediaStorageProviderKind.s3Compatible) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _s3EndpointCtrl,
            decoration: const InputDecoration(
              labelText: 'S3 Endpoint URL (R2 / Backblaze B2 / MinIO)',
              hintText: 'https://<account>.r2.cloudflarestorage.com',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _s3BucketCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Bucket Name',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _s3RegionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Region',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _s3AccessCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Access Key ID (stored in OS secure store)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _s3SecretCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Secret Access Key (stored in OS secure store)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ],
        if (_cfg.kind == MediaStorageProviderKind.googleDriveStub) ...[
          const SizedBox(height: 8),
          const Text(
            'Google Drive is exposed as a stub interface for future OAuth sync and is not wired yet.',
            style: TextStyle(fontSize: 12),
          ),
        ],
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _save,
            child: const Text('Save Storage Provider'),
          ),
        ),
      ],
    );
  }
}
