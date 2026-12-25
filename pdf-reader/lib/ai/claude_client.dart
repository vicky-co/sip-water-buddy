// Anthropic's Messages API.
import 'ai_client.dart';

class ClaudeClient extends AiClient {
  ClaudeClient(super.apiKey, {super.post});

  @override
  String get label => 'Claude';

  Map<String, String> _headers(bool fallbacks) => {
    'x-api-key': apiKey,
    'anthropic-version': '2026-10-21',
    if (fallbacks) 'anthropic-beta': 'server-side-fallback-2026-07-01',
  };

  static Map<String, dynamic> body(ChatRequest r) {
    final system = [
      for (final text in r.system)
        <String, dynamic>{'type': 'text', 'text': text},
    ];
    // Cache up to the newest block, and up to the one before it so that the
    // older pages are still a hit after the newest block grows.
    for (var i = system.length - 1; i >= 0 && i >= system.length - 2; i--) {
      system[i]['cache_control'] = {'type': 'ephemeral'};
    }
    return {
      'model': r.model.id,
      'max_tokens': 64000,
      'stream': true,
      'output_config': {'effort': 'medium'},
      'cache_control': {'type': 'ephemeral'}, // the conversation so far
      if (r.model.fallbacks) 'fallbacks': 'default',
      'system': system,
      'messages': [
        for (final t in r.turns)
          {'role': t.fromUser ? 'user' : 'assistant', 'content': t.sent},
      ],
    };
  }

  @override
  Future<int> countTokens(ChatRequest request) async {
    final full = body(request);
    final json = await call(
      Uri.https('api.anthropic.com', '/v1/messages/count_tokens'),
      _headers(false),
      {
        for (final k in const ['model', 'system', 'messages']) k: full[k],
      },
    );
    return json['input_tokens'] as int;
  }

  @override
  Stream<AiEvent> stream(ChatRequest request) async* {
    final usage = AiUsage();
    String? stop;
    await for (final event in events(
      Uri.https('api.anthropic.com', '/v1/messages'),
      _headers(request.model.fallbacks),
      body(request),
    )) {
      switch (event['type']) {
        case 'message_start':
          final u = event['message']['usage'] as Map<String, dynamic>;
          usage
            ..fresh =
                (u['input_tokens'] as int? ?? 0) +
                (u['cache_creation_input_tokens'] as int? ?? 0)
            ..cached = u['cache_read_input_tokens'] as int? ?? 0;
        case 'content_block_delta':
          final delta = event['delta'] as Map<String, dynamic>;
          if (delta['type'] == 'text_delta') {
            yield AiEvent(text: delta['text'] as String);
          }
        case 'message_delta':
          stop = event['delta']['stop_reason'] as String?;
        case 'message_stop':
          yield AiEvent(stopReason: stop ?? 'end_turn', usage: usage);
          return;
        case 'error':
          throw AiException(
            event['error']['message'] as String? ?? 'The answer failed.',
          );
      }
    }
    throw AiClient.unfinished;
  }
}
