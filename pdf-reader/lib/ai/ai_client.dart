// The three assistants, over plain HTTPS: none has an official Dart SDK.
import 'dart:convert';
import 'dart:io';

import 'claude_client.dart';
import 'gemini_client.dart';
import 'openai_client.dart';

class AiModel {
  const AiModel(
    this.id,
    this.name,
    this.note, {
    this.inputPrice,
    this.fallbacks = false,
  });

  final String id, name, note;

  /// US dollars per million input tokens, where known.
  final double? inputPrice;
  final bool fallbacks; // Claude: retry elsewhere if a safety check declines
}

enum AiProvider {
  claude(
    'Claude',
    'a Claude API key from platform.claude.com. A claude.ai Pro or Max '
        'subscription does not include API access.',
    'Anthropic',
    [
      AiModel(
        'claude-opus-5-6',
        'Claude Opus 5.6',
        'Best answers',
        inputPrice: 4,
        fallbacks: true,
      ),
      AiModel(
        'claude-sonnet-5-6',
        'Claude Sonnet 5.6',
        'Half the price',
        inputPrice: 2,
        fallbacks: true,
      ),
      AiModel(
        'claude-haiku-5-5',
        'Claude Haiku 5.5',
        'Cheapest and quickest',
        inputPrice: 0.1,
      ),
    ],
  ),
  gemini(
    'Gemini',
    'a Gemini API key from aistudio.google.com. A Gemini app subscription is '
        'not the same as API access.',
    'Google',
    [
      AiModel('gemini-4-hydrogen', 'Gemini 4 Hydrogen', 'Recommended'),
      AiModel('gemini-3.8-flash', 'Gemini 3.8 Flash', 'Quicker'),
      AiModel('gemini-3.5-flash-lite', 'Gemini 3.5 Flash-Lite', 'Lightest'),
    ],
  ),
  chatgpt(
    'ChatGPT',
    'an OpenAI API key from platform.openai.com. A ChatGPT Plus or Pro '
        'subscription does not include API access.',
    'OpenAI',
    [
      AiModel('gpt-6.2-sol', 'GPT-6.2 Sol', 'Balanced'),
      AiModel('gpt-6.3-astra', 'GPT-6.3 Astra', 'Most capable, costs more'),
      AiModel('gpt-6-luna', 'GPT-6 Luna', 'Cheapest and quickest'),
    ],
  );

  const AiProvider(this.label, this.keyHelp, this.company, this.models);

  final String label, keyHelp, company;
  final List<AiModel> models;

  AiModel model(String? id) =>
      models.firstWhere((m) => m.id == id, orElse: () => models.first);

  AiClient client(String key, {Post? post}) => switch (this) {
    claude => ClaudeClient(key, post: post),
    gemini => GeminiClient(key, post: post),
    chatgpt => OpenAiClient(key, post: post),
  };
}

/// One message of a conversation.
class ChatTurn {
  ChatTurn(this.fromUser, this.text, {String? sent}) : sent = sent ?? text;

  factory ChatTurn.fromJson(Map<String, dynamic> j) => ChatTurn(
    j['user'] as bool,
    j['text'] as String,
    sent: j['sent'] as String?,
  );

  final bool fromUser;
  final String text; // as shown
  /// As sent, which can carry a note of where the reader was. Kept so that
  /// later requests repeat it byte for byte and stay cached.
  final String sent;

  Map<String, dynamic> toJson() => {
    'user': fromUser,
    'text': text,
    if (sent != text) 'sent': sent,
  };
}

/// A request in terms every provider understands.
class ChatRequest {
  const ChatRequest({
    required this.model,
    required this.system,
    required this.turns,
  });

  final AiModel model;

  /// The instructions, then the document in blocks. Always first and in the
  /// same order, so providers can cache it.
  final List<String> system;
  final List<ChatTurn> turns;
}

class AiException implements Exception {
  const AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AiUsage {
  AiUsage({this.fresh = 0, this.cached = 0});

  int fresh, cached; // input tokens billed in full, and reused from cache
}

class AiEvent {
  const AiEvent({this.text = '', this.stopReason, this.usage});
  final String text; // the next piece of the answer
  /// Set on the last event: `end_turn`, `max_tokens` or `refusal`.
  final String? stopReason;
  final AiUsage? usage;
}

/// An HTTP request whose response arrives line by line. A null body is a GET.
typedef Post = Future<(int, Stream<String>)> Function(
  Uri url,
  Map<String, String> headers,
  String? body,
);

abstract class AiClient {
  AiClient(this.apiKey, {Post? post}) : _post = post;

  final String apiKey;
  final Post? _post;
  HttpClient? _http;

  String get label;

  /// Input tokens a request would use. Free, so it also checks a key.
  Future<int> countTokens(ChatRequest request);

  Stream<AiEvent> stream(ChatRequest request);

  /// Drops the connection, ending any answer still arriving.
  void close() => _http?.close(force: true);

  Future<(int, Stream<String>)> _send(
    Uri url,
    Map<String, String> headers,
    Object body,
  ) async {
    final text = jsonEncode(body);
    if (_post != null) return _post(url, headers, text);
    final client = _http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final request = await client.postUrl(url);
    request.headers.set('content-type', 'application/json');
    headers.forEach(request.headers.set);
    request.add(utf8.encode(text));
    final response = await request.close();
    return (
      response.statusCode,
      response.transform(utf8.decoder).transform(const LineSplitter()),
    );
  }

  AiException _failure(int status, String body) {
    String? detail;
    try {
      detail = (jsonDecode(body) as Map)['error']['message'] as String?;
    } catch (_) {}
    return AiException(switch (status) {
      401 || 403 =>
        '$label did not accept the API key.'
            '${detail == null ? '' : ' $detail'}',
      413 => 'That is too much text for one request.',
      429 => 'Rate limit or quota reached. Wait, or check your plan.',
      503 || 529 => '$label is busy. Try again shortly.',
      _ => detail ?? '$label returned an error ($status).',
    });
  }

  /// A POST that answers with one JSON object.
  Future<Map<String, dynamic>> call(
    Uri url,
    Map<String, String> headers,
    Object body,
  ) async {
    final (status, lines) = await _send(url, headers, body);
    final text = await lines.join('\n');
    if (status != 200) throw _failure(status, text);
    return jsonDecode(text) as Map<String, dynamic>;
  }

  /// A POST that answers with server-sent events.
  Stream<Map<String, dynamic>> events(
    Uri url,
    Map<String, String> headers,
    Object body,
  ) async* {
    final (status, lines) = await _send(url, headers, body);
    if (status != 200) throw _failure(status, await lines.join('\n'));
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]') return;
      yield jsonDecode(data) as Map<String, dynamic>;
    }
  }

  static const unfinished = AiException(
    'The connection ended before the answer did.',
  );
}
