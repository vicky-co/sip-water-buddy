import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/library/library_store.dart';

void main() {
  test('focus mode and paper page are remembered', () async {
    final dir = Directory.systemTemp.createTempSync('modes');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LibraryStore(dir);
    await store.load();
    expect((store.focusMode, store.paperMode), (false, false));
    await store.setFocusMode(true);
    await store.setPaperMode(true);
    await store.setShelfLayout(4, 5);
    final again = LibraryStore(dir);
    await again.load();
    expect((again.focusMode, again.paperMode), (true, true));
    expect((again.columns, again.shelfRows), (4, 5));
  });

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pagely'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'books and reading position survive a restart; removal deletes',
    () async {
      final source = File('${dir.path}/My Novel.pdf')
        ..writeAsStringSync('%PDF');
      final store = LibraryStore(Directory('${dir.path}/lib'));
      await store.load();
      final book = await store.add(source.path);
      book
        ..page = 4
        ..pageCount = 9
        ..opened = DateTime.now();
      await store.save();

      final again = LibraryStore(store.root);
      await again.load();
      expect(again.books.single.title, 'My Novel');
      expect(again.books.single.progress, 0.5);

      await again.remove(again.books.single);
      expect(again.books, isEmpty);
      expect(store.pdfOf(book).existsSync(), isFalse);
      expect(source.existsSync(), isTrue);
    },
  );

  test('a damaged index is set aside, not overwritten', () async {
    File('${dir.path}/library.json').writeAsStringSync('{oops');
    final store = LibraryStore(dir);
    await store.load();
    expect(store.books, isEmpty);
    expect(File('${dir.path}/library.json.damaged').existsSync(), isTrue);
  });
}
