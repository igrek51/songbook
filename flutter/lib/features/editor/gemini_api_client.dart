import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/chords/chords.dart';
import '../../core/models/enums.dart';
import '../../core/storage/storage_providers.dart';

const String _geminiApiKeyStorageKey = 'byok_gemini_api_key';

/// Optional Bring-Your-Own-Key Google Gemini REST client (calls Google AI Studio
/// directly from the user's device; the key is stored locally in SecureKvStore
/// and never sent to Songbook servers).
class GeminiByokClient {
  GeminiByokClient({
    required this.readApiKey,
    required this.writeApiKey,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 45),
              ),
            );

  final Future<String?> Function() readApiKey;
  final Future<void> Function(String? key) writeApiKey;
  final Dio _dio;

  Future<({String formatted, String? validationWarning})> formatWithGemini({
    required String title,
    String? artist,
    String? rawInput,
    required ChordsNotation notation,
    bool forceSharpNotes = false,
  }) async {
    final apiKey = (await readApiKey())?.trim();
    if (apiKey == null || apiKey.isEmpty) {
      throw StateError('Enter your Gemini API key first.');
    }

    final prompt = AiChordHelper.buildPrompt(
      title: title,
      artist: artist,
      rawInput: rawInput,
      notation: notation,
    );

    late final Response<Map<String, Object?>> response;
    try {
      response = await _dio.post<Map<String, Object?>>(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent',
        options: Options(headers: {'x-goog-api-key': apiKey}),
        data: {
          'contents': [
            {
              'parts': [
                {'text': prompt},
              ],
            },
          ],
        },
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      String? apiMessage;
      final body = e.response?.data;
      if (body is Map && body['error'] is Map) {
        apiMessage = (body['error'] as Map)['message']?.toString();
      }
      final detail = apiMessage != null && apiMessage.isNotEmpty
          ? apiMessage
          : (status != null
                ? 'HTTP $status from Gemini API'
                : 'Network error calling Gemini API');
      throw StateError(detail);
    }

    final data = response.data ?? const <String, Object?>{};
    final candidates = data['candidates'];
    String? text;
    if (candidates is List && candidates.isNotEmpty) {
      final first = candidates.first;
      if (first is Map) {
        final content = first['content'];
        if (content is Map && content['parts'] is List) {
          final parts = content['parts'] as List<Object?>;
          text = parts
              .whereType<Map<Object?, Object?>>()
              .map((p) => p['text']?.toString() ?? '')
              .join('\n')
              .trim();
        }
      }
    }

    if (text == null || text.isEmpty) {
      throw StateError('Gemini returned an empty response.');
    }

    return AiChordHelper.sanitizeAndValidate(
      text,
      notation: notation,
      forceSharpNotes: forceSharpNotes,
    );
  }
}

final geminiByokClientProvider = Provider<GeminiByokClient>((ref) {
  final kv = ref.watch(secureKvStoreProvider);
  return GeminiByokClient(
    readApiKey: () => kv.read(_geminiApiKeyStorageKey),
    writeApiKey: (key) async {
      if (key == null || key.trim().isEmpty) {
        await kv.delete(_geminiApiKeyStorageKey);
      } else {
        await kv.write(_geminiApiKeyStorageKey, key.trim());
      }
    },
  );
});
