// Claude's Messages API over plain HTTPS: there is no official Dart SDK.
import 'dart:convert';
import 'dart:io';

class AiModel {
  const AiModel(this.id, this.name, this.note, this.inputPrice,
      {this.fallbacks = false});

  final String id, name, note;
  final double inputPrice; // US dollars per million tokens
  final bool fallbacks; // retry elsewhere if a safety check declines
}

const aiModels = [
  AiModel('claude-opus-5-6', 'Claude Opus 5.6', 'Best answers', 4,
      fallbacks: true),
  AiModel('claude-sonnet-5-6', 'Claude Sonnet 5.6', 'Half the price', 2,
      fallbacks: true),
  AiModel('claude-haiku-5-5', 'Claude Haiku 5.5', 'Cheapest and quickest', 0.1),
];

class AiException implements Exception {
  const AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AiUsage {
  int input = 0, cacheWrite = 0, cacheRead = 0;
}

class AiEvent {
  const AiEvent({this.text = '', this.stopReason, this.usage});
  final String text; // the next piece of the answer
  final String? stopReason; // set on the last event
  final AiUsage? usage;
}

/// A POST whose response arrives line by line.
typedef Post = Future<(int, Stream<String>)> Function(
    Uri url, Map<String, String> headers, String body);

class ClaudeClient {
  ClaudeClient(this.apiKey, {Post? post}) : _post = post;

  final String apiKey;
  final Post? _post;
  HttpClient? _http;

  Future<(int, Stream<String>)> _send(
      String path, Map<String, dynamic> body) async {
    final url = Uri.https('api.anthropic.com', path);
    final headers = {
      'content-type': 'application/json',
      'x-api-key': apiKey,
      'anthropic-version': '2026-10-21',
      if (body.containsKey('fallbacks'))
        'anthropic-beta': 'server-side-fallback-2026-07-01',
    };
    if (_post != null) return _post(url, headers, jsonEncode(body));
    final client = _http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final request = await client.postUrl(url);
    headers.forEach(request.headers.set);
    request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close();
    return (
      response.statusCode,
      response.transform(utf8.decoder).transform(const LineSplitter())
    );
  }

  /// Drops the connection, ending any answer still arriving.
  void close() => _http?.close(force: true);

  static AiException _failure(int status, String body) {
    String? detail;
    try {
      detail = (jsonDecode(body) as Map)['error']['message'] as String?;
    } catch (_) {}
    return AiException(switch (status) {
      401 => 'Claude did not accept the API key.',
      413 => 'That is too much text for one request.',
      429 => 'Rate limit reached. Wait a little and try again.',
      529 => 'Claude is busy. Try again shortly.',
      _ => detail ?? 'Claude returned an error ($status).',
    });
  }

  Future<Map<String, dynamic>> _call(
      String path, Map<String, dynamic> body) async {
    final (status, lines) = await _send(path, body);
    final text = await lines.join('\n');
    if (status != 200) throw _failure(status, text);
    return jsonDecode(text) as Map<String, dynamic>;
  }

  /// Input tokens a request would use. Free, so it also checks a key.
  Future<int> countTokens(Map<String, dynamic> request) async {
    final body = {
      for (final k in const ['model', 'system', 'messages'])
        if (request[k] != null) k: request[k],
    };
    final json = await _call('/v1/messages/count_tokens', body);
    return json['input_tokens'] as int;
  }

  Stream<AiEvent> stream(Map<String, dynamic> request) async* {
    final (status, lines) = await _send('/v1/messages', request);
    if (status != 200) throw _failure(status, await lines.join('\n'));
    final usage = AiUsage();
    String? stopReason;
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final event =
          jsonDecode(line.substring(5).trim()) as Map<String, dynamic>;
      switch (event['type']) {
        case 'message_start':
          final u = event['message']['usage'] as Map<String, dynamic>;
          usage
            ..input = u['input_tokens'] as int? ?? 0
            ..cacheWrite = u['cache_creation_input_tokens'] as int? ?? 0
            ..cacheRead = u['cache_read_input_tokens'] as int? ?? 0;
        case 'content_block_delta':
          final delta = event['delta'] as Map<String, dynamic>;
          if (delta['type'] == 'text_delta') {
            yield AiEvent(text: delta['text'] as String);
          }
        case 'message_delta':
          stopReason = event['delta']['stop_reason'] as String?;
        case 'message_stop':
          yield AiEvent(stopReason: stopReason ?? 'end_turn', usage: usage);
          return;
        case 'error':
          throw AiException(
              event['error']['message'] as String? ?? 'The answer failed.');
      }
    }
    throw const AiException('The connection ended before the answer did.');
  }
}
