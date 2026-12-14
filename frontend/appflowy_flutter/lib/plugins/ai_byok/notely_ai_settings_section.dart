import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/ai_byok/secure_key_store.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category.dart';
import 'package:flutter/material.dart';

/// Settings panel allowing users to configure their own BYOK AI provider
/// (OpenAI-compatible, Anthropic-compatible, or custom Base URL + model),
/// storing the API key strictly in the OS keyring / Keystore.
class NotelyBYOKAISettingsSection extends StatefulWidget {
  const NotelyBYOKAISettingsSection({super.key});

  @override
  State<NotelyBYOKAISettingsSection> createState() =>
      _NotelyBYOKAISettingsSectionState();
}

class _NotelyBYOKAISettingsSectionState
    extends State<NotelyBYOKAISettingsSection> {
  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();

  AIProviderKind _provider = AIProviderKind.openAiCompatible;
  bool _loading = true;
  bool _hasSavedKey = false;
  String _backendNote = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cfg = await NotelyAIByokService.instance.loadConfig();
    final key = await NotelyAIByokService.instance.loadApiKey();
    if (!mounted) return;
    setState(() {
      _provider = cfg.provider;
      _baseUrlCtrl.text = cfg.baseUrl;
      _modelCtrl.text = cfg.model;
      _hasSavedKey = (key ?? '').isNotEmpty;
      _backendNote = OsSecureKeyStore.instance.currentBackend.label;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final cfg = NotelyAIConfig(
      provider: _provider,
      baseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? _provider.defaultBaseUrl
          : _baseUrlCtrl.text.trim(),
      model: _modelCtrl.text.trim().isEmpty
          ? _provider.defaultModel
          : _modelCtrl.text.trim(),
    );
    await NotelyAIByokService.instance.saveConfig(cfg);
    var note = _backendNote;
    if (_apiKeyCtrl.text.trim().isNotEmpty) {
      final backend = await NotelyAIByokService.instance.saveApiKey(
        _apiKeyCtrl.text.trim(),
      );
      _apiKeyCtrl.clear();
      _hasSavedKey = true;
      note = backend.label;
    }
    if (mounted) {
      setState(() => _backendNote = note);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved AI provider config ($note).')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return SettingsCategory(
      title: 'Bring Your Own AI Key (BYOK)',
      description:
          'Configure OpenAI-compatible, Anthropic-compatible, or local Ollama/custom base URLs. '
          'API keys are stored only in OS secure storage ($_backendNote) and never written to plain text.',
      children: [
        DropdownButtonFormField<AIProviderKind>(
          // ignore: deprecated_member_use
          value: _provider,
          decoration: const InputDecoration(
            labelText: 'Provider Type',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: AIProviderKind.values
              .map(
                (p) => DropdownMenuItem(value: p, child: Text(p.label)),
              )
              .toList(),
          onChanged: (p) {
            if (p == null) return;
            setState(() {
              _provider = p;
              _baseUrlCtrl.text = p.defaultBaseUrl;
              _modelCtrl.text = p.defaultModel;
            });
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _baseUrlCtrl,
          decoration: const InputDecoration(
            labelText: 'Base URL',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _modelCtrl,
          decoration: const InputDecoration(
            labelText: 'Model Name',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _apiKeyCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: _hasSavedKey
                ? 'API Key (stored in OS keyring — enter new value to replace)'
                : 'API Key',
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              onPressed: _save,
              child: const Text('Save AI Config & Key'),
            ),
            if (_hasSavedKey)
              OutlinedButton(
                onPressed: () async {
                  await NotelyAIByokService.instance.clearApiKey();
                  if (mounted) setState(() => _hasSavedKey = false);
                },
                child: const Text('Clear Stored Key'),
              ),
            Text(
              'Store: $_backendNote',
              style: TextStyle(fontSize: 11.5, color: theme.hintColor),
            ),
          ],
        ),
      ],
    );
  }
}
