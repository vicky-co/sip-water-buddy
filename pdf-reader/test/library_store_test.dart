import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/library/book.dart';
import 'package:pagely/library/library_store.dart';

void main() {
  test('a set section is kept with the book', () {
    final book = Book(id: '1', title: 't');
    expect(Book.fromJson(book.toJson()).area, isNull);
    book.area = const Rect.fromLTRB(0.1, 0.2, 0.6, 0.5);
    expect(Book.fromJson(book.toJson()).area, book.area);
    expect(
      Book.fromJson({
        ...book.toJson(),
        'area': [1, 1, 0, 0],
      }).area,
      isNull,
    );
  });

  test('a dragged order is kept', () async {
    final dir = Directory.systemTemp.createTempSync('order');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pdf = File('${dir.path}/a.pdf')..writeAsStringSync('x');
    final store = LibraryStore(dir);
    await store.load();
    for (final name in ['a', 'b', 'c', 'd']) {
      await store.add(pdf.path, name: '$name.pdf');
    }
    store.sort = ShelfSort.title;
    List<String> titles(LibraryStore s) => [for (final b in s.books) b.title];
    Book named(String t) => store.books.firstWhere((b) => b.title == t);

    await store.move([named('a')], onto: named('c'));
    expect(titles(store), ['b', 'c', 'a', 'd']);
    await store.move([named('d'), named('a')], onto: named('b'));
    expect(titles(store), ['a', 'd', 'b', 'c']);
    await store.move([named('a')]);
    expect(titles(store), ['d', 'b', 'c', 'a']);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final again = LibraryStore(dir);
    await again.load();
    expect(again.sort, ShelfSort.custom);
    expect(titles(again), ['d', 'b', 'c', 'a']);
  });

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
