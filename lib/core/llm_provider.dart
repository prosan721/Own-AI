import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../l10n/app_strings.dart';
import 'agent_session_memory.dart';
import 'device_tier_manager.dart';

/// Pluggable AI provider interface. Supports optional user-supplied cloud LLM
/// keys (stored strictly in flutter_secure_storage) AND clean on-device LLM
/// slots (1B–2B / 3B–4B quantized GGUF via llama.cpp / LiteRT).
abstract class LlmProvider {
  String get providerName;

  Future<String> generateReply({
    required String prompt,
    required AppLanguage language,
    required List<ConversationTurn> recentTurns,
    required DeviceTier effectiveTier,
  });
}

/// Secure configuration keys for user-supplied LLM API settings.
class LlmConfigStore {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions.defaultOptions,
  );

  static const _keyApiKey = 'llm_user_api_key';
  static const _keyEndpoint = 'llm_custom_endpoint';
  static const _keyModel = 'llm_model_name';
  static const _keyMode = 'llm_provider_mode'; // 'auto' | 'gemini' | 'openai'
  static const _keyLocalModelPath = 'llm_local_model_path';

  Future<void> saveConfig({
    required String apiKey,
    required String endpoint,
    required String model,
    required String mode,
    String localModelPath = '',
  }) async {
    await _storage.write(key: _keyApiKey, value: apiKey.trim());
    await _storage.write(key: _keyEndpoint, value: endpoint.trim());
    await _storage.write(key: _keyModel, value: model.trim());
    await _storage.write(key: _keyMode, value: mode.trim());
    await _storage.write(key: _keyLocalModelPath, value: localModelPath.trim());
  }

  Future<Map<String, String>> loadConfig() async {
    return {
      'apiKey': await _storage.read(key: _keyApiKey) ?? '',
      'endpoint': await _storage.read(key: _keyEndpoint) ?? '',
      'model': await _storage.read(key: _keyModel) ?? '',
      'mode': await _storage.read(key: _keyMode) ?? 'auto',
      'localModelPath': await _storage.read(key: _keyLocalModelPath) ?? '',
    };
  }

  Future<void> clearApiKey() => _storage.delete(key: _keyApiKey);
}

/// Calls a user-supplied Gemini or OpenAI-compatible REST endpoint directly
/// from the phone (zero custom middleware).
class UserCloudLlmProvider implements LlmProvider {
  UserCloudLlmProvider({required this.configStore, http.Client? client})
      : _client = client ?? http.Client();

  final LlmConfigStore configStore;
  final http.Client _client;

  @override
  String get providerName => 'User Cloud LLM (Direct API)';

  @override
  Future<String> generateReply({
    required String prompt,
    required AppLanguage language,
    required List<ConversationTurn> recentTurns,
    required DeviceTier effectiveTier,
  }) async {
    final cfg = await configStore.loadConfig();
    final apiKey = cfg['apiKey'] ?? '';
    if (apiKey.isEmpty) {
      throw StateError('NO_API_KEY');
    }

    final mode = cfg['mode'] ?? 'auto';
    final endpoint = cfg['endpoint'] ?? '';
    final model = cfg['model'] ?? '';

    final systemInstruction = switch (language) {
      AppLanguage.bengali =>
        'তুমি Own AI, একজন বন্ধুত্বপূর্ণ ব্যক্তিগত ভয়েস অ্যাসিস্ট্যান্ট। সবসময় সংক্ষিপ্ত ১-২ বাক্যে স্বাভাবিক বাংলায় উত্তর দাও।',
      AppLanguage.hindi =>
        'आप Own AI हैं, एक दोस्ताना व्यक्तिगत वॉइस असिस्टेंट। हमेशा संक्षिप्त 1-2 वाक्यों में स्वाभाविक हिन्दी में उत्तर दें।',
      AppLanguage.english =>
        'You are Own AI, a friendly personal voice assistant. Reply concisely in 1-2 natural spoken sentences.',
    };

    if (mode == 'gemini' || (mode == 'auto' && endpoint.isEmpty)) {
      final targetModel = model.isEmpty ? 'gemini-2.5-flash' : model;
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$targetModel:generateContent',
      );
      final contents = [
        for (final turn in recentTurns)
          {
            'role': turn.role == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': turn.text},
            ],
          },
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
          ],
        },
      ];
      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            },
            body: jsonEncode({
              'systemInstruction': {
                'parts': [
                  {'text': systemInstruction},
                ],
              },
              'contents': contents,
              'generationConfig': {'maxOutputTokens': 140},
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('CLOUD_HTTP_${response.statusCode}');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = (data['candidates'] as List?) ?? [];
      if (candidates.isEmpty) return '';
      final parts =
          ((candidates.first as Map)['content'] as Map?)?['parts'] as List? ??
              [];
      return parts
          .whereType<Map>()
          .map((p) => p['text']?.toString() ?? '')
          .join(' ')
          .trim();
    }

    // OpenAI-compatible chat completions endpoint.
    final url = endpoint.isEmpty
        ? 'https://api.openai.com/v1/chat/completions'
        : endpoint;
    final targetModel = model.isEmpty ? 'gpt-4o-mini' : model;
    final messages = [
      {'role': 'system', 'content': systemInstruction},
      for (final turn in recentTurns)
        {'role': turn.role, 'content': turn.text},
      {'role': 'user', 'content': prompt},
    ];
    final response = await _client
        .post(
          Uri.parse(url),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': targetModel,
            'messages': messages,
            'max_tokens': 140,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw StateError('CLOUD_HTTP_${response.statusCode}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final choices = (data['choices'] as List?) ?? [];
    if (choices.isEmpty) return '';
    final msg = (choices.first as Map)['message'] as Map?;
    return (msg?['content'] ?? '').toString().trim();
  }
}

/// Clean stub slot for quantized on-device LLMs (~1B–2B on Mid, ~3B–4B on High).
/// Avoids bundling multi-GB weights into the APK so GitHub Actions builds cleanly.
class OnDeviceLlmStubProvider implements LlmProvider {
  const OnDeviceLlmStubProvider({this.modelPath = ''});

  final String modelPath;

  @override
  String get providerName => 'On-Device GGUF Slot (llama.cpp / LiteRT)';

  bool get isModelAttached => modelPath.trim().isNotEmpty;

  @override
  Future<String> generateReply({
    required String prompt,
    required AppLanguage language,
    required List<ConversationTurn> recentTurns,
    required DeviceTier effectiveTier,
  }) async {
    if (effectiveTier == DeviceTier.low) {
      throw StateError('LOCAL_LLM_DISABLED_ON_LOW_TIER');
    }
    if (!isModelAttached) {
      throw StateError('NO_LOCAL_GGUF_WEIGHT_FILE');
    }
    // Extension hook: invoke llama.cpp FFI / LiteRT runtime pointing at [modelPath].
    throw UnimplementedError(
      'Bind llama.cpp or LiteRT native library to run GGUF model at $modelPath',
    );
  }
}

/// Deterministic zero-network fallback used when neither a local GGUF runtime
/// nor a user cloud API key is configured.
class LocalRuleFallbackProvider implements LlmProvider {
  const LocalRuleFallbackProvider();

  @override
  String get providerName => 'Offline Local Fallback';

  @override
  Future<String> generateReply({
    required String prompt,
    required AppLanguage language,
    required List<ConversationTurn> recentTurns,
    required DeviceTier effectiveTier,
  }) async {
    return AppStrings(language).pick(
      bn: 'আমি এখন অফলাইন মোডে আছি। কল, SMS, নোটস, মিউজিক বা YouTube কমান্ড দিন, অথবা সেটিংস থেকে Cloud LLM API কী যোগ করুন।',
      hi: 'मैं अभी ऑफलाइन मोड में हूँ। कॉल, SMS, नोट्स, म्यूजिक या YouTube कमांड दें, या सेटिंग्स से Cloud LLM API कुंजी जोड़ें।',
      en: 'I am in offline mode right now. Try Call, SMS, Notes, Music, or YouTube commands, or add a Cloud LLM API key in Settings.',
    );
  }
}
