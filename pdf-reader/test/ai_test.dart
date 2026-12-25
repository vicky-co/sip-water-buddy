import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/ai/api_key.dart';
import 'package:pagely/ai/book_chat.dart';
import 'package:pagely/ai/chat_screen.dart';
import 'package:pagely/ai/claude_client.dart';
import 'package:pagely/library/book.dart';
import 'package:pagely/library/library_store.dart';

class MemoryKeys extends ApiKeyStore {
  String? value = 'sk-test';
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String key) async => value = key;
  @override
  Future<void> delete() async => value = null;
}

List<String> sse(String answer, {String stop = 'end_turn'}) => [
      for (final e in [
        {
          'type': 'message_start',
          'message': {
            'usage': {'input_tokens': 12, 'cache_read_input_tokens': 900}
          }
        },
        {
          'type': 'content_block_delta',
          'delta': {'type': 'thinking_delta', 'thinking': 'hidden'}
        },
        {
          'type': 'content_block_delta',
          'delta': {'type': 'text_delta', 'text': answer}
        },
        {
          'type': 'message_delta',
          'delta': {'stop_reason': stop}
        },
        {'type': 'message_stop'},
      ]) ...['event: x', 'data: ${jsonEncode(e)}', '']
    ];

void main() {
  final pages = [for (var i = 1; i <= 50; i++) 'words of page $i'];
  Map<String, dynamic> request(Iterable<int> shared,
          {AiModel? model, List<ChatTurn>? history}) =>
      buildRequest(
        model: model ?? aiModels.first,
        title: 'T',
        pages: pages,
        shared: shared,
        history: history ?? [ChatTurn(true, 'q')],
      );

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
    expect([for (final b in after) b['cache_control'] != null],
        [false, true, true]);
  });

  test('fallbacks go with the models that offer them', () {
    expect(request([0])['fallbacks'], 'default');
    expect(request([0], model: aiModels.last).containsKey('fallbacks'), isFalse);
  });

  test('a long conversation is trimmed to start on a question', () {
    final history = [
      for (var i = 0; i < 31; i++) ChatTurn(i.isEven, 'm$i'),
    ];
    final messages = request([0], history: history)['messages'] as List;
    expect(messages.first['role'], 'user');
    expect(messages.length, lessThanOrEqualTo(20));
    expect(messages.last['content'], 'm30');
  });

  test('the answer streams in; errors are explained', () async {
    ClaudeClient answering(int status, List<String> lines) => ClaudeClient('k',
        post: (_, _, _) async => (status, Stream.fromIterable(lines)));

    final events = await answering(200, sse('Hello')).stream({}).toList();
    expect(events.map((e) => e.text).join(), 'Hello');
    expect(events.last.stopReason, 'end_turn');
    expect(events.last.usage!.cacheRead, 900);

    await expectLater(answering(401, ['{}']).stream({}).toList(),
        throwsA(isA<AiException>()));
    await expectLater(
        answering(200, sse('Hi').sublist(0, 9)).stream({}).toList(),
        throwsA(isA<AiException>()));
  });

  group('chat screen', () {
    late Directory dir;
    late LibraryStore store;
    late List<Map<String, dynamic>> sent;
    var status = 200;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> open(WidgetTester tester) async {
      status = 200;
      sent = [];
      await tester.runAsync(() async {
        dir = Directory.systemTemp.createTempSync('chat');
        store = LibraryStore(dir);
        await store.load();
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(MaterialApp(
        home: ChatScreen(
          store: store,
          book: Book(id: 'b', title: 'T', page: 1, read: {0}),
          keys: MemoryKeys(),
          extractPages: () async => pages,
          client: (key) => ClaudeClient(key, post: (url, _, body) async {
            sent.add(jsonDecode(body) as Map<String, dynamic>);
            if (url.path.endsWith('count_tokens')) {
              return (200, Stream.value('{"input_tokens": 250000}'));
            }
            return (status, Stream.fromIterable(sse('An answer')));
          }),
        ),
      ));
      await settle(tester);
    }

    Future<void> ask(WidgetTester tester, String question) async {
      await tester.enterText(find.byType(TextField), question);
      await tester.tap(find.byTooltip('Send'));
      await settle(tester);
    }

    testWidgets('asks about the pages read, and keeps the conversation',
        (tester) async {
      await open(tester);
      await ask(tester, 'Who is the keeper?');
      expect(find.text('An answer'), findsOneWidget);
      final body = jsonEncode(sent.single);
      expect(body, contains('words of page 2'));
      expect(body, isNot(contains('words of page 3')));
      final saved = await tester.runAsync(BookFiles(dir, 'b').history);
      expect(saved!.map((t) => t.text), ['Who is the keeper?', 'An answer']);
    });

    testWidgets('the whole PDF is sent only after confirming', (tester) async {
      await open(tester);
      await tester.tap(find.text('Whole PDF'));
      await settle(tester);
      expect(find.textContaining('250000 tokens'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      await ask(tester, 'one');
      expect(jsonEncode(sent.last), isNot(contains('words of page 50')));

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
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'again?');
    });
  });
}
