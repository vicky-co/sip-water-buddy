// Google's Gemini Interactions API. Shapes follow the official
// @google/genai SDK, version 3.12.0.
import 'ai_client.dart';

class GeminiClient extends AiClient {
  GeminiClient(super.apiKey, {super.post});

  @override
  String get label => 'Gemini';

  static const _host = 'generativelanguage.googleapis.com';

  Map<String, String> get _headers => {
        'x-goog-api-key': apiKey,
        'api-revision': '2026-05-20',
      };

  static Map<String, dynamic> body(ChatRequest r) => {
        'model': r.model.id,
        'stream': true,
        'store': false, // the phone keeps the conversation
        'system_instruction': r.system.join('\n'),
        'input': [
          for (final t in r.turns)
            {
              'type': t.fromUser ? 'user_input' : 'model_output',
              'content': [
                {'type': 'text', 'text': t.sent}
              ],
            },
        ],
      };

  @override
  Future<int> countTokens(ChatRequest r) async {
    // This endpoint takes no system instruction, so count it as content.
    final json = await call(
        Uri.https(_host, '/v1beta/models/${r.model.id}:countTokens'),
        _headers, {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': r.system.join('\n')},
            for (final t in r.turns) {'text': t.sent},
          ],
        }
      ],
    });
    return json['totalTokens'] as int;
  }

  @override
  Stream<AiEvent> stream(ChatRequest request) async* {
    await for (final event in events(
        Uri.https(_host, '/v1beta/interactions', {'alt': 'sse'}),
        _headers,
        body(request))) {
      switch (event['event_type']) {
        case 'step.delta':
          final delta = event['delta'] as Map<String, dynamic>;
          if (delta['type'] == 'text') {
            yield AiEvent(text: delta['text'] as String);
          }
        case 'interaction.completed':
          final done = event['interaction'] as Map<String, dynamic>;
          final status = done['status'] as String?;
          if (status == 'failed') {
            throw const AiException('Gemini could not finish the answer.');
          }
          final u = done['usage'] as Map<String, dynamic>? ?? const {};
          final cached = u['total_cached_tokens'] as int? ?? 0;
          yield AiEvent(
            stopReason: status == 'incomplete' ? 'max_tokens' : 'end_turn',
            usage: AiUsage(
                fresh: (u['total_input_tokens'] as int? ?? 0) - cached,
                cached: cached),
          );
          return;
        case 'error':
          throw AiException(
              (event['error'] as Map?)?['message'] as String? ??
                  'The answer failed.');
      }
    }
    throw AiClient.unfinished;
  }
}
