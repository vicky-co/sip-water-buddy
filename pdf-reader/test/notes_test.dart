import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/dictionary/dictionary.dart';
import 'package:pagely/notes/notes.dart';
import 'package:pagely/notes/notes_store.dart';
import 'package:pagely/text/page_text.dart';

/// Lays out lines of text on a 20-column grid.
PageText layout(List<String> lines) {
  final text = StringBuffer();
  final boxes = <Rect>[];
  for (var row = 0; row < lines.length; row++) {
    final line = '${lines[row]}\n';
    for (var col = 0; col < line.length; col++) {
      text.write(line[col]);
      boxes.add(
        line[col] == '\n'
            ? Rect.zero
            : Rect.fromLTWH(col * 0.05, row * 0.1, 0.05, 0.08),
      );
    }
  }
  return PageText(text.toString(), boxes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('selection', () {
    final page = layout(['the lamp-keeper', 'counted them.']);

    test('a press picks the whole word without punctuation', () {
      final i = page.charAt(const Offset(0.42, 0.14))!;
      final (a, b) = page.wordAt(i);
      expect(page.textFor(a, b), 'them');
      final (c, d) = page.wordAt(page.charAt(const Offset(0.27, 0.02))!);
      expect(page.textFor(c, d), 'lamp-keeper');
    });

    test('a range over two lines gives one rectangle per line', () {
      expect(page.rectsFor(4, 23), hasLength(2));
      expect(page.textFor(4, 23), 'lamp-keeper counted');
    });

    test('a press on blank paper selects nothing', () {
      expect(page.charAt(const Offset(0.5, 0.9)), isNull);
    });
  });

  test('an odd-sized page is centred on its leaf, not stretched', () {
    expect(fitInSheet(0.7, 0.7), const Rect.fromLTWH(0, 0, 1, 1));
    expect(fitInSheet(1.4, 0.7), const Rect.fromLTWH(0, 0.25, 1, 0.5));
    expect(fitInSheet(0.35, 0.7), const Rect.fromLTWH(0.25, 0, 0.5, 1));
  });

  group('dictionary', () {
    final dictionary = Dictionary();

    test('finds base forms of inflected words', () async {
      Future<List<String>> words(String w) async => [
        for (final e in await dictionary.lookup(w)) e.word,
      ];
      expect(await words('Lamps,'), contains('lamp'));
      expect(await words('running'), contains('run'));
      expect(await words('stopped'), contains('stop'));
      expect(await words('studies'), contains('study'));
      expect(await words('went'), contains('go'));
      expect(await words('keeper\u2019s'), contains('keeper'));
      expect(await words('zzqxv'), isEmpty);
    });

    test('gives definitions with their part of speech', () async {
      final entry = (await dictionary.lookup('island')).first;
      expect(entry.definitions.first.part, 'noun');
      expect(entry.definitions.first.text, contains('land'));
    });
  });

  test('notes survive a restart; words outlive their book', () async {
    final dir = Directory.systemTemp.createTempSync('notes');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = NotesStore(dir);
    Highlight mark(String id, int start, int end) => Highlight(
      id: id,
      page: 2,
      start: start,
      end: end,
      text: id,
      rects: const [Rect.fromLTRB(0.1, 0.2, 0.3, 0.25)],
    );
    await store.toggleBookmark('a', 3);
    await store.addHighlight('a', mark('one', 0, 10));
    await store.addHighlight('a', mark('two', 5, 20)); // replaces "one"
    for (final bookId in ['a', 'a', 'b']) {
      await store.saveWord(
        SavedWord(
          word: 'tide',
          meanings: const ['noun: a rise of water'],
          bookId: bookId,
          bookTitle: 'Book $bookId',
          page: 1,
        ),
      );
    }

    final again = NotesStore(dir);
    await again.load();
    expect(again.isBookmarked('a', 3), isTrue);
    expect(again.highlights('a').single.text, 'two');
    expect(again.words(), hasLength(2));
    expect(again.words(bookId: 'a'), hasLength(1));

    await again.forgetBook('a');
    expect(again.bookmarks('a'), isEmpty);
    expect(again.highlights('a'), isEmpty);
    expect(again.words(bookId: 'a').single.bookTitle, 'Book a');
  });
}
