import 'dart:convert';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('BYOK AI config persists without storing plaintext secrets', () async {
    const cfg = NotelyAIConfig(
      provider: AIProviderKind.anthropicCompatible,
      baseUrl: 'https://api.anthropic.com/v1',
      model: 'claude-3-5-sonnet-latest',
    );
    await NotelyAIByokService.instance.saveConfig(cfg);
    final loaded = await NotelyAIByokService.instance.loadConfig();
    expect(loaded.provider, AIProviderKind.anthropicCompatible);
    expect(loaded.model, 'claude-3-5-sonnet-latest');

    final prefs = await SharedPreferences.getInstance();
    final jsonText = jsonEncode(loaded.toJson());
    expect(jsonText, isNot(contains('apiKey')));
    expect(prefs.getString('notely_ai_byok_config_v1'), isNotNull);
  });

  test('OpenAI & Anthropic BYOK payloads, endpoints & parsers work offline', () {
    const openAiCfg = NotelyAIConfig(
      baseUrl: 'https://api.openai.com/v1/',
    );
    expect(
      NotelyAIByokService.resolveEndpointUri(openAiCfg).toString(),
      'https://api.openai.com/v1/chat/completions',
    );
    final openAiPayload = NotelyAIByokService.buildRequestPayload(
      config: openAiCfg,
      systemPrompt: 'sys',
      userPrompt: 'Summarize',
      contextText: 'Note body',
    );
    expect((openAiPayload['messages'] as List).length, 2);
    expect(
      NotelyAIByokService.parseResponseText(
        provider: AIProviderKind.openAiCompatible,
        responseBody: jsonEncode({
          'choices': [
            {
              'message': {'content': 'Clean summary'},
            },
          ],
        }),
      ),
      'Clean summary',
    );

    const claudeCfg = NotelyAIConfig(
      provider: AIProviderKind.anthropicCompatible,
      baseUrl: 'https://api.anthropic.com/v1',
      model: 'claude-3-5-sonnet-latest',
    );
    expect(
      NotelyAIByokService.resolveEndpointUri(claudeCfg).toString(),
      'https://api.anthropic.com/v1/messages',
    );
    expect(
      NotelyAIByokService.parseResponseText(
        provider: AIProviderKind.anthropicCompatible,
        responseBody: jsonEncode({
          'content': [
            {'type': 'text', 'text': 'Claude summary'},
          ],
        }),
      ),
      'Claude summary',
    );
  });

  test('Locked encrypted page hook excludes pages from AI context registry', () {
    NotelyActiveEditorRegistry.isPageLockedChecker = (id) => id == 'secret_view';
    expect(
      NotelyActiveEditorRegistry.isPageEncryptedAndLocked('secret_view'),
      isTrue,
    );
    expect(
      NotelyActiveEditorRegistry.isPageEncryptedAndLocked('public_view'),
      isFalse,
    );
    NotelyActiveEditorRegistry.isPageLockedChecker = null;
  });
}
