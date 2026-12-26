import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/ai/api_key.dart';
import 'package:pagely/ai/book_chat.dart';
import 'package:pagely/ai/chat_screen.dart';
import 'package:pagely/ai/claude_app.dart';
import 'package:pagely/ai/claude_client.dart';
import 'package:pagely/ai/floating_window.dart';
import 'package:pagely/ai/voice.dart';
import 'package:pagely/ai/gemini_client.dart';
import 'package:pagely/ai/openai_client.dart';
import 'package:pagely/library/book.dart';
import 'package:pagely/library/library_store.dart';

class MemoryKeys extends ApiKeyStore {
  final values = {for (final p in AiProvider.values) p: 'key-${p.name}'};
  @override
  Future<String?> read(AiProvider p) async => values[p];
  @override
  Future<void> write(AiProvider p, String key) async => values[p] = key;
  @override
  Future<void> delete(AiProvider p) async => values.remove(p);
}

class FakeVoice extends VoiceInput {
  String? failure;
  @override
  Future<String> listen(void Function(String) onPartial) async {
    if (failure != null) throw VoiceException(failure!);
    onPartial('who is');
    return 'who is the keeper';
  }

  @override
  Future<void> cancel() async {}
}

List<String> data(List<Map<String, dynamic>> events) => [
  for (final e in events) ...['data: ${jsonEncode(e)}', ''],
];

List<String> sse(String answer, {String stop = 'end_turn'}) => [
  for (final e in [
    {
      'type': 'message_start',
      'message': {
        'usage': {'input_tokens': 12, 'cache_read_input_tokens': 900},
      },
    },
    {
      'type': 'content_block_delta',
      'delta': {'type': 'thinking_delta', 'thinking': 'hidden'},
    },
    {
      'type': 'content_block_delta',
      'delta': {'type': 'text_delta', 'text': answer},
    },
    {
      'type': 'message_delta',
      'delta': {'stop_reason': stop},
    },
    {'type': 'message_stop'},
  ]) ...['event: x', 'data: ${jsonEncode(e)}', ''],
];

void main() {
  final pages = [for (var i = 1; i <= 50; i++) 'words of page $i'];
  ChatRequest chat(
    Iterable<int> shared, {
    AiModel? model,
    List<ChatTurn>? history,
  }) => buildRequest(
    model: model ?? AiProvider.claude.models.first,
    pages: pages,
    shared: shared,
    history: history ?? [ChatTurn(true, 'q')],
  );
  Map<String, dynamic> request(
    Iterable<int> shared, {
    AiModel? model,
    List<ChatTurn>? history,
  }) => ClaudeClient.body(chat(shared, model: model, history: history));

  test('a long share keeps the pages nearest the current one', () {
    final text = shareText(
      question: 'q',
      pages: pages,
      shared: Iterable.generate(50),
      current: 24,
      limit: 400,
    );
    expect(text.length, lessThanOrEqualTo(400));
    expect(text, contains('words of page 25'));
    expect(text, isNot(contains('words of page 1\n')));
  });

  test('only the shared pages are sent', () {
    final body = jsonEncode(request([0, 1]));
    expect(body, contains('words of page 2'));
    expect(body, isNot(contains('words of page 3')));
  });

  test('reading further leaves earlier cached blocks unchanged', () {
    final before = request(Iterable.generate(25))['system'] as List;
    final after = request(Iterable.generate(30))['system'] as List;
    expect(after[0]['text'], before[0]['text']);
    expect(after[1]['text'], before[1]['text']); // pages 1 to 20
    expect(after[2]['text'], isNot(before[2]['text']));
    expect(
      [for (final b in after) b['cache_control'] != null],
      [false, true, true],
    );
  });

  test('fallbacks go with the models that offer them', () {
    expect(request([0])['fallbacks'], 'default');
    expect(
      request([
        0,
      ], model: AiProvider.claude.models.last).containsKey('fallbacks'),
      isFalse,
    );
  });

  test('a long conversation is trimmed to start on a question', () {
    final history = [for (var i = 0; i < 31; i++) ChatTurn(i.isEven, 'm$i')];
    final messages = request([0], history: history)['messages'] as List;
    expect(messages.first['role'], 'user');
    expect(messages.length, lessThanOrEqualTo(20));
    expect(messages.last['content'], 'm30');
  });

  test('the answer streams in; errors are explained', () async {
    ClaudeClient answering(int status, List<String> lines) => ClaudeClient(
      'k',
      post: (_, _, _) async => (status, Stream.fromIterable(lines)),
    );
    final q = chat([0]);

    final events = await answering(200, sse('Hello')).stream(q).toList();
    expect(events.map((e) => e.text).join(), 'Hello');
    expect(events.last.stopReason, 'end_turn');
    expect(events.last.usage!.cached, 900);

    await expectLater(
      answering(401, ['{}']).stream(q).toList(),
      throwsA(isA<AiException>()),
    );
    await expectLater(
      answering(200, sse('Hi').sublist(0, 9)).stream(q).toList(),
      throwsA(isA<AiException>()),
    );
  });

  group('other providers', () {
    late Uri url;
    late Map<String, String> headers;
    AiClient answering(AiProvider p, List<String> lines, [int status = 200]) =>
        p.client(
          'secret',
          post: (u, h, _) async {
            url = u;
            headers = h;
            return (status, Stream.fromIterable(lines));
          },
        );

    ChatRequest asking(AiProvider p) => chat(
      [0],
      model: p.models.first,
      history: [ChatTurn(true, 'a'), ChatTurn(false, 'b'), ChatTurn(true, 'c')],
    );

    test('Gemini: request and streamed answer', () async {
      const p = AiProvider.gemini;
      final body = GeminiClient.body(asking(p));
      expect(body['system_instruction'], contains('words of page 1'));
      expect(
        [for (final s in body['input'] as List) s['type']],
        ['user_input', 'model_output', 'user_input'],
      );
      expect(body['store'], isFalse);

      final events = await answering(
        p,
        data([
          {
            'event_type': 'step.delta',
            'delta': {'type': 'thought_summary'},
          },
          {
            'event_type': 'step.delta',
            'delta': {'type': 'text', 'text': 'Hi'},
          },
          {
            'event_type': 'interaction.completed',
            'interaction': {
              'status': 'completed',
              'usage': {'total_input_tokens': 100, 'total_cached_tokens': 60},
            },
          },
        ]),
      ).stream(asking(p)).toList();
      expect(events.map((e) => e.text).join(), 'Hi');
      expect((events.last.usage!.fresh, events.last.usage!.cached), (40, 60));
      expect(url.path, '/v1beta/interactions');
      expect(url.toString(), isNot(contains('secret')));
      expect(headers['x-goog-api-key'], 'secret');
    });

    test('ChatGPT: request and streamed answer', () async {
      const p = AiProvider.chatgpt;
      final body = OpenAiClient.body(asking(p));
      expect(body['instructions'], contains('words of page 1'));
      expect(
        [for (final m in body['input'] as List) m['role']],
        ['user', 'assistant', 'user'],
      );
      expect(body['store'], isFalse);

      final events = await answering(
        p,
        data([
          {'type': 'response.output_text.delta', 'delta': 'Hi'},
          {
            'type': 'response.completed',
            'response': {
              'usage': {
                'input_tokens': 100,
                'input_tokens_details': {'cached_tokens': 60},
              },
            },
          },
        ]),
      ).stream(asking(p)).toList();
      expect(events.map((e) => e.text).join(), 'Hi');
      expect(events.last.stopReason, 'end_turn');
      expect((events.last.usage!.fresh, events.last.usage!.cached), (40, 60));
      expect(url.path, '/v1/responses');
      expect(headers['authorization'], 'Bearer secret');
    });

    test('failures and cut-off answers are errors', () async {
      for (final p in AiProvider.values) {
        await expectLater(
          answering(p, ['{}'], 401).stream(asking(p)).toList(),
          throwsA(isA<AiException>()),
        );
        await expectLater(
          answering(p, []).stream(asking(p)).toList(),
          throwsA(isA<AiException>()),
        );
      }
      await expectLater(
        answering(
          AiProvider.chatgpt,
          data([
            {
              'type': 'response.failed',
              'response': {
                'error': {'message': 'no'},
              },
            },
          ]),
        ).stream(asking(AiProvider.chatgpt)).toList(),
        throwsA(isA<AiException>()),
      );
    });
  });

  testWidgets('the window drags, resizes and shrinks, keeping its content', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              FloatingWindow(
                title: 'Ask AI',
                onClose: () => closed = true,
                builder: (context, titleBar) => Material(
                  child: Column(
                    children: [
                      titleBar(const Text('Ask AI'), const []),
                      const TextField(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, 'half typed');
    final before = tester.getRect(field);

    await tester.drag(find.text('Ask AI'), const Offset(-100, -50));
    await tester.pump();
    expect(tester.getRect(field).left, lessThan(before.left));

    final width = tester.getSize(field).width;
    await tester.drag(find.byKey(const Key('resize')), const Offset(-80, 0));
    await tester.pump();
    expect(tester.getSize(field).width, greaterThan(width));

    await tester.tap(find.byTooltip('Minimise'));
    await tester.pump();
    expect(field, findsNothing);
    await tester.tap(find.byTooltip('Open Ask AI'));
    await tester.pump();
    expect(find.text('half typed'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    expect(closed, isTrue);
  });

  group('chat screen', () {
    late Directory dir;
    late LibraryStore store;
    late List<Map<String, dynamic>> sent;
    late List<String> hosts;
    var status = 200;
    late List<String> shared;
    var installed = true;
    var connected = true;
    final voice = FakeVoice();

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> open(WidgetTester tester) async {
      status = 200;
      sent = [];
      hosts = [];
      shared = [];
      await tester.runAsync(() async {
        dir = Directory.systemTemp.createTempSync('chat');
        store = LibraryStore(dir);
        await store.load();
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(
            store: store,
            book: Book(id: 'b', title: 'T', page: 1, read: {0}),
            keys: connected ? MemoryKeys() : (MemoryKeys()..values.clear()),
            voice: voice,
            share: (text) async {
              shared.add(text);
              return installed;
            },
            extractPages: () async => pages,
            client: (p, key) => p.client(
              key,
              post: (url, _, body) async {
                hosts.add(url.host);
                sent.add(jsonDecode(body!) as Map<String, dynamic>);
                if (url.path.endsWith('count_tokens')) {
                  return (200, Stream.value('{"input_tokens": 250000}'));
                }
                if (url.host == 'api.openai.com') {
                  return (
                    200,
                    Stream.fromIterable(
                      data([
                        {
                          'type': 'response.output_text.delta',
                          'delta': 'From ChatGPT',
                        },
                        {'type': 'response.completed', 'response': {}},
                      ]),
                    ),
                  );
                }
                return (status, Stream.fromIterable(sse('An answer')));
              },
            ),
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> ask(WidgetTester tester, String question) async {
      await tester.enterText(find.byType(TextField), question);
      await tester.tap(find.byTooltip('Send'));
      await settle(tester);
    }

    testWidgets('asks about the pages read, and keeps the conversation', (
      tester,
    ) async {
      await open(tester);
      await ask(tester, 'Who is the keeper?');
      expect(find.text('An answer'), findsOneWidget);
      final body = jsonEncode(sent.single);
      expect(body, contains('words of page 2'));
      expect(body, isNot(contains('words of page 3')));
      final saved = await tester.runAsync(
        () => BookFiles(dir, 'b').history(AiProvider.claude),
      );
      expect(saved!.map((t) => t.text), ['Who is the keeper?', 'An answer']);
    });

    testWidgets('another assistant is sent nothing from the first', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.textContaining('Sharing'));
      await settle(tester);
      await tester.tap(find.text('Whole PDF'));
      await settle(tester);
      await tester.tap(find.text('Share whole PDF'));
      await settle(tester);
      await ask(tester, 'first');
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('Assistant and key'));
      await settle(tester);
      await tester.tap(find.text('ChatGPT'));
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('ChatGPT'), findsOneWidget);
      await ask(tester, 'second');
      expect(find.text('From ChatGPT'), findsOneWidget);
      expect([for (final m in sent.last['input'] as List) m['role']], ['user']);
      expect(jsonEncode(sent.last), isNot(contains('first')));
      expect(jsonEncode(sent.last), isNot(contains('An answer')));
      expect(jsonEncode(sent.last), isNot(contains('words of page 50')));
      expect(hosts.last, 'api.openai.com');
      expect(
        hosts.sublist(0, hosts.length - 1),
        everyElement(anyOf('api.anthropic.com', 'api.openai.com')),
      );
      expect(hosts.where((h) => h == 'api.openai.com'), hasLength(1));
    });

    testWidgets('sends to the Claude app without a key, after asking', (
      tester,
    ) async {
      connected = false;
      await open(tester);
      await tester.enterText(find.byType(TextField), 'Explain this');
      await tester.tap(find.text('Send to Claude app'));
      await settle(tester);
      expect(shared, isEmpty);
      await tester.tap(find.textContaining('Send pages read'));
      await settle(tester);
      expect(shared.single, startsWith('Explain this'));
      expect(shared.single, contains('words of page 2'));
      expect(shared.single, isNot(contains('words of page 3')));
      expect(sent, isEmpty);

      installed = false;
      await tester.tap(find.text('Send to Claude app'));
      await settle(tester);
      await tester.tap(find.text('Send whole PDF'));
      await settle(tester);
      expect(shared.last, contains('words of page 50'));
      expect(find.textContaining('Could not open'), findsOneWidget);
      connected = installed = true;
    });

    testWidgets('a spoken question fills the box and waits to be sent', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byTooltip('Speak'));
      await settle(tester);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'who is the keeper',
      );
      expect(sent, isEmpty);

      voice.failure = 'No offline speech';
      await tester.tap(find.byTooltip('Speak'));
      await settle(tester);
      expect(find.text('No offline speech'), findsOneWidget);
      voice.failure = null;
    });

    testWidgets('a ready question is sent with one tap', (tester) async {
      await open(tester);
      await tester.tap(find.text('Explain this page'));
      await settle(tester);
      expect(jsonEncode(sent.single), contains('Explain the page I am on.'));
      expect(find.text('An answer'), findsOneWidget);
    });

    testWidgets('the whole PDF is sent only after confirming', (tester) async {
      await open(tester);
      await tester.tap(find.textContaining('Sharing'));
      await settle(tester);
      await tester.tap(find.text('Whole PDF'));
      await settle(tester);
      expect(find.textContaining('250000 tokens'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      await ask(tester, 'one');
      expect(jsonEncode(sent.last), isNot(contains('words of page 50')));

      await tester.tap(find.textContaining('Sharing'));
      await settle(tester);
      await tester.tap(find.text('Whole PDF'));
      await settle(tester);
      await tester.tap(find.text('Share whole PDF'));
      await settle(tester);
      await ask(tester, 'two');
      expect(jsonEncode(sent.last), contains('words of page 50'));
    });

    testWidgets('a failed question stays in the box', (tester) async {
      await open(tester);
      status = 429;
      await ask(tester, 'again?');
      expect(find.textContaining('Rate limit'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'again?',
      );
    });
  });
}
