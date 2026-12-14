import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/ai_byok/secure_key_store.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AIProviderKind {
  openAiCompatible(
    'openai',
    'OpenAI-compatible',
    'https://api.openai.com/v1',
    'gpt-4o-mini',
  ),
  anthropicCompatible(
    'anthropic',
    'Anthropic-compatible',
    'https://api.anthropic.com/v1',
    'claude-3-5-sonnet-latest',
  ),
  custom(
    'custom',
    'Custom Base URL (OpenAI schema)',
    'http://localhost:11434/v1',
    'llama3.2',
  );

  const AIProviderKind(
    this.id,
    this.label,
    this.defaultBaseUrl,
    this.defaultModel,
  );
  final String id;
  final String label;
  final String defaultBaseUrl;
  final String defaultModel;

  static AIProviderKind fromId(String? raw) {
    return AIProviderKind.values.firstWhere(
      (k) => k.id == raw,
      orElse: () => AIProviderKind.openAiCompatible,
    );
  }
}

class NotelyAIConfig {
  const NotelyAIConfig({
    this.provider = AIProviderKind.openAiCompatible,
    this.baseUrl = 'https://api.openai.com/v1',
    this.model = 'gpt-4o-mini',
    this.temperature = 0.3,
  });

  factory NotelyAIConfig.fromJson(Map<String, dynamic> json) {
    final kind = AIProviderKind.fromId(json['provider']?.toString());
    return NotelyAIConfig(
      provider: kind,
      baseUrl: json['baseUrl']?.toString().isNotEmpty == true
          ? json['baseUrl'].toString()
          : kind.defaultBaseUrl,
      model: json['model']?.toString().isNotEmpty == true
          ? json['model'].toString()
          : kind.defaultModel,
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.3,
    );
  }

  final AIProviderKind provider;
  final String baseUrl;
  final String model;
  final double temperature;

  NotelyAIConfig copyWith({
    AIProviderKind? provider,
    String? baseUrl,
    String? model,
    double? temperature,
  }) =>
      NotelyAIConfig(
        provider: provider ?? this.provider,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        temperature: temperature ?? this.temperature,
      );

  /// Only non-secret config is stored in prefs. API key lives solely in
  /// [OsSecureKeyStore].
  Map<String, dynamic> toJson() => {
        'provider': provider.id,
        'baseUrl': baseUrl,
        'model': model,
        'temperature': temperature,
      };
}

/// Optional callback hook registered by Security / Encryption service (Item #45)
/// so locked encrypted pages are strictly excluded from AI context.
typedef PageLockChecker = bool Function(String viewId);

class NotelyActiveEditorRegistry {
  NotelyActiveEditorRegistry._();

  static final Map<String, EditorState> _editors = {};
  static PageLockChecker? isPageLockedChecker;

  static void register(String viewId, EditorState editorState) {
    _editors[viewId] = editorState;
  }

  static void unregister(String viewId, [EditorState? match]) {
    if (match == null || identical(_editors[viewId], match)) {
      _editors.remove(viewId);
    }
  }

  static EditorState? get(String viewId) => _editors[viewId];

  static bool isPageEncryptedAndLocked(String viewId) =>
      isPageLockedChecker?.call(viewId) ?? false;

  static String extractSelectedText(EditorState state) {
    final sel = state.selection;
    if (sel == null || sel.isCollapsed) return '';
    return state.getTextInSelection(sel).join('\n').trim();
  }

  static String extractDocumentText(EditorState state) {
    final buf = StringBuffer();
    for (final node in state.document.root.children) {
      _collectNodeText(node, buf);
    }
    return buf.toString().trim();
  }

  static void _collectNodeText(Node node, StringBuffer buf) {
    final t = node.delta?.toPlainText().trim() ?? '';
    if (t.isNotEmpty) {
      buf.writeln(t);
    }
    for (final child in node.children) {
      _collectNodeText(child, buf);
    }
  }
}

class NotelyAIByokService {
  NotelyAIByokService._();

  static final NotelyAIByokService instance = NotelyAIByokService._();

  static const String _configKey = 'notely_ai_byok_config_v1';
  static const String _secretKeyName = 'ai_provider_api_key';

  Future<NotelyAIConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_configKey);
    if (raw == null || raw.isEmpty) return const NotelyAIConfig();
    try {
      return NotelyAIConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const NotelyAIConfig();
    }
  }

  Future<void> saveConfig(NotelyAIConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_configKey, jsonEncode(cfg.toJson()));
  }

  Future<SecureStorageBackend> saveApiKey(String key) =>
      OsSecureKeyStore.instance.setSecret(_secretKeyName, key);

  Future<String?> loadApiKey() =>
      OsSecureKeyStore.instance.getSecret(_secretKeyName);

  Future<void> clearApiKey() =>
      OsSecureKeyStore.instance.deleteSecret(_secretKeyName);

  /// Pure request builder (tested cleanly with zero network dependencies).
  static Map<String, dynamic> buildRequestPayload({
    required NotelyAIConfig config,
    required String systemPrompt,
    required String userPrompt,
    required String contextText,
  }) {
    final composedUser = contextText.trim().isEmpty
        ? userPrompt
        : 'Context:\n"""\n${contextText.trim()}\n"""\n\nRequest:\n$userPrompt';

    if (config.provider == AIProviderKind.anthropicCompatible) {
      return {
        'model': config.model,
        'max_tokens': 1600,
        'temperature': config.temperature,
        'system': systemPrompt,
        'messages': [
          {'role': 'user', 'content': composedUser},
        ],
      };
    }

    return {
      'model': config.model,
      'temperature': config.temperature,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': composedUser},
      ],
    };
  }

  static Uri resolveEndpointUri(NotelyAIConfig config) {
    final clean = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (config.provider == AIProviderKind.anthropicCompatible) {
      return Uri.parse(
        clean.endsWith('/messages') ? clean : '$clean/messages',
      );
    }
    return Uri.parse(
      clean.endsWith('/chat/completions') ? clean : '$clean/chat/completions',
    );
  }

  static String? parseResponseText({
    required AIProviderKind provider,
    required String responseBody,
  }) {
    final decoded = jsonDecode(responseBody);
    if (decoded is! Map<String, dynamic>) return null;
    if (provider == AIProviderKind.anthropicCompatible) {
      final content = decoded['content'] as List<dynamic>? ?? const [];
      final textParts = content
          .whereType<Map<String, dynamic>>()
          .where((c) => c['type'] == 'text')
          .map((c) => c['text']?.toString() ?? '')
          .where((t) => t.isNotEmpty)
          .toList();
      if (textParts.isNotEmpty) return textParts.join('\n').trim();
    } else {
      final choices = decoded['choices'] as List<dynamic>? ?? const [];
      if (choices.isNotEmpty) {
        final msg = (choices.first as Map<String, dynamic>)['message'];
        if (msg is Map<String, dynamic>) {
          return msg['content']?.toString().trim();
        }
      }
    }
    return null;
  }

  /// Sends an explicit user-triggered prompt to the configured BYOK endpoint.
  Future<String> sendPrompt({
    required String systemPrompt,
    required String userPrompt,
    required String contextText,
  }) async {
    final cfg = await loadConfig();
    final apiKey = (await loadApiKey())?.trim() ?? '';
    if (apiKey.isEmpty && cfg.provider != AIProviderKind.custom) {
      throw StateError(
        'No API key found in OS secure storage. Configure your key in Settings -> AI.',
      );
    }

    final uri = resolveEndpointUri(cfg);
    final payload = buildRequestPayload(
      config: cfg,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      contextText: contextText,
    );

    final client = HttpClient();
    try {
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      if (cfg.provider == AIProviderKind.anthropicCompatible) {
        req.headers.set('x-api-key', apiKey);
        req.headers.set('anthropic-version', '2023-06-01');
      } else if (apiKey.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $apiKey');
      }
      req.add(utf8.encode(jsonEncode(payload)));

      final res = await req.close().timeout(const Duration(seconds: 45));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Provider HTTP ${res.statusCode}: $body');
      }
      return parseResponseText(provider: cfg.provider, responseBody: body) ??
          '(Empty response from provider)';
    } finally {
      client.close(force: true);
    }
  }
}
