// OpenAI's Responses API. Shapes follow the official openai SDK, version
// 7.82.1.
import 'ai_client.dart';

class OpenAiClient extends AiClient {
  OpenAiClient(super.apiKey, {super.post});

  @override
  String get label => 'ChatGPT';

  static const _host = 'api.openai.com';

  Map<String, String> get _headers => {'authorization': 'Bearer $apiKey'};

  static Map<String, dynamic> _input(ChatRequest r) => {
        'model': r.model.id,
        'instructions': r.system.join('\n'),
        'input': [
          for (final t in r.turns)
            {'role': t.fromUser ? 'user' : 'assistant', 'content': t.sent},
        ],
      };

  static Map<String, dynamic> body(ChatRequest r) => {
        ..._input(r),
        'stream': true,
        'store': false, // the phone keeps the conversation
        if (r.cacheKey.isNotEmpty) 'prompt_cache_key': r.cacheKey,
      };

  @override
  Future<int> countTokens(ChatRequest request) async {
    final json = await call(Uri.https(_host, '/v1/responses/input_tokens'),
        _headers, _input(request));
    return json['input_tokens'] as int;
  }

  @override
  Stream<AiEvent> stream(ChatRequest request) async* {
    var refused = false;
    await for (final event in events(
        Uri.https(_host, '/v1/responses'), _headers, body(request))) {
      switch (event['type']) {
        case 'response.output_text.delta':
          yield AiEvent(text: event['delta'] as String);
        case 'response.refusal.delta':
          refused = true;
        case 'response.completed' || 'response.incomplete':
          final response = event['response'] as Map<String, dynamic>;
          final u = response['usage'] as Map<String, dynamic>? ?? const {};
          final cached =
              (u['input_tokens_details'] as Map?)?['cached_tokens'] as int? ??
                  0;
          final reason =
              (response['incomplete_details'] as Map?)?['reason'] as String?;
          yield AiEvent(
            stopReason: refused || reason == 'content_filter'
                ? 'refusal'
                : event['type'] == 'response.incomplete'
                    ? 'max_tokens'
                    : 'end_turn',
            usage: AiUsage(
                fresh: (u['input_tokens'] as int? ?? 0) - cached,
                cached: cached),
          );
          return;
        case 'response.failed':
          throw AiException((event['response']['error'] as Map?)?['message']
                  as String? ??
              'The answer failed.');
        case 'error':
          throw AiException(
              event['message'] as String? ?? 'The answer failed.');
      }
    }
    throw AiClient.unfinished;
  }
}
