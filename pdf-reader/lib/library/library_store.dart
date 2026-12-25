import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../notes/notes_store.dart';
import 'book.dart';

enum ShelfSort { recent, title, added }

/// The shelf: imported PDFs, their covers and reading positions, on disk.
class LibraryStore extends ChangeNotifier {
  LibraryStore(this.root) : notes = NotesStore(root);

  final Directory root;
  final NotesStore notes;
  final List<Book> _books = [];
  ShelfSort _sort = ShelfSort.recent;
  Future<void> _writes = Future.value();

  File get _settings => File(p.join(root.path, 'settings.json'));
  bool _onlineMeanings = true;

  /// Whether words missing from the bundled dictionary are looked up online.
  bool get onlineMeanings => _onlineMeanings;
  Future<void> setOnlineMeanings(bool value) async {
    _onlineMeanings = value;
    notifyListeners();
    await _settings.writeAsString(jsonEncode({'onlineMeanings': value}));
  }

  File get _index => File(p.join(root.path, 'library.json'));
  File pdfOf(Book b) => File(p.join(root.path, '${b.id}.pdf'));
  File coverOf(Book b) => File(p.join(root.path, '${b.id}.png'));

  ShelfSort get sort => _sort;
  set sort(ShelfSort value) {
    _sort = value;
    notifyListeners();
  }

  List<Book> get books {
    int byTitle(Book a, Book b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return [..._books]..sort(switch (_sort) {
        ShelfSort.title => byTitle,
        ShelfSort.added => (a, b) => b.added.compareTo(a.added),
        ShelfSort.recent => (a, b) =>
            (b.opened ?? b.added).compareTo(a.opened ?? a.added),
      });
  }

  Future<void> load() async {
    await root.create(recursive: true);
    await notes.load();
    if (await _settings.exists()) {
      try {
        final j = jsonDecode(await _settings.readAsString()) as Map;
        _onlineMeanings = j['onlineMeanings'] != false;
      } catch (_) {
        _onlineMeanings = false; // unreadable: don't send anything
      }
    }
    if (!await _index.exists()) return;
    try {
      final list = jsonDecode(await _index.readAsString()) as List;
      _books
        ..clear()
        ..addAll(list.map((j) => Book.fromJson(j as Map<String, dynamic>)));
    } on FormatException {
      // Keep the damaged index for recovery instead of overwriting it.
      await _index.rename('${_index.path}.damaged');
    }
    notifyListeners();
  }

  Future<Book> add(String sourcePath, {String? name}) async {
    var n = DateTime.now().microsecondsSinceEpoch;
    while (_books.any((b) => b.id == '$n')) {
      n++;
    }
    final book = Book(
      id: '$n',
      title: p.basenameWithoutExtension(name ?? sourcePath),
    );
    await File(sourcePath).copy(pdfOf(book).path);
    _books.add(book);
    await save();
    return book;
  }

  Future<void> remove(Book book) async {
    _books.remove(book);
    for (final f in [pdfOf(book), coverOf(book)]) {
      if (await f.exists()) await f.delete();
    }
    await notes.forgetBook(book.id);
    await save();
  }

  /// Writes are queued so that quick page turns cannot interleave.
  Future<void> save() {
    notifyListeners();
    return _writes = _writes.then((_) async {
      final tmp = File('${_index.path}.tmp');
      await tmp.writeAsString(jsonEncode([for (final b in _books) b.toJson()]));
      await tmp.rename(_index.path);
    });
  }
}
