import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../ai/book_chat.dart';
import '../notes/notes_store.dart';
import 'book.dart';

/// `custom` is the order the reader has dragged the books into.
enum ShelfSort { recent, title, added, custom }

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
  Future<void> setOnlineMeanings(bool value) {
    _onlineMeanings = value;
    return _saveSettings();
  }

  bool _focusMode = false, _paperMode = false;
  int _columns = 0, _shelfRows = 0; // zero: chosen to suit the screen

  /// Books across a shelf and shelves down the screen.
  int get columns => _columns;
  int get shelfRows => _shelfRows;
  Future<void> setShelfLayout(int columns, int rows) {
    _columns = columns;
    _shelfRows = rows;
    return _saveSettings();
  }

  /// Nothing but the page: screen kept on, notifications quietened.
  bool get focusMode => _focusMode;
  Future<void> setFocusMode(bool value) {
    _focusMode = value;
    return _saveSettings();
  }

  /// Pages drawn as on an e-reader.
  bool get paperMode => _paperMode;
  Future<void> setPaperMode(bool value) {
    _paperMode = value;
    return _saveSettings();
  }

  AiProvider _provider = AiProvider.claude;
  final Map<String, String> _models = {}; // chosen model per provider

  AiProvider get aiProvider => _provider;
  AiModel get aiModel => _provider.model(_models[_provider.name]);

  Future<void> setAiProvider(AiProvider value) {
    _provider = value;
    return _saveSettings();
  }

  Future<void> setAiModel(String id) {
    _models[_provider.name] = id;
    return _saveSettings();
  }

  Future<void> _saveSettings() {
    notifyListeners();
    return _settings.writeAsString(
      jsonEncode({
        'onlineMeanings': _onlineMeanings,
        'focusMode': _focusMode,
        'paperMode': _paperMode,
        'columns': _columns,
        'shelfRows': _shelfRows,
        'sort': _sort.name,
        'aiProvider': _provider.name,
        'aiModels': _models,
      }),
    );
  }

  File get _index => File(p.join(root.path, 'library.json'));
  File pdfOf(Book b) => File(p.join(root.path, '${b.id}.pdf'));
  File coverOf(Book b) => File(p.join(root.path, '${b.id}.png'));

  ShelfSort get sort => _sort;
  set sort(ShelfSort value) {
    _sort = value;
    _saveSettings();
  }

  List<Book> get books {
    int byTitle(Book a, Book b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (_sort == ShelfSort.custom) return [..._books];
    return [..._books]..sort(switch (_sort) {
      ShelfSort.title => byTitle,
      ShelfSort.added => (a, b) => b.added.compareTo(a.added),
      _ => (a, b) => (b.opened ?? b.added).compareTo(a.opened ?? a.added),
    });
  }

  /// Puts [moving] where [onto] is, or at the end, and keeps that order.
  Future<void> move(Iterable<Book> moving, {Book? onto}) {
    final order = books;
    final moved = order.where(moving.contains).toList();
    if (moved.isEmpty || moved.contains(onto)) return Future.value();
    // Moving forwards lands after the target, moving back before it.
    final after =
        onto != null && order.indexOf(moved.first) < order.indexOf(onto);
    order.removeWhere(moved.contains);
    order.insertAll(
      onto == null ? order.length : order.indexOf(onto) + (after ? 1 : 0),
      moved,
    );
    _books
      ..clear()
      ..addAll(order);
    sort = ShelfSort.custom;
    return save();
  }

  Future<void> load() async {
    await root.create(recursive: true);
    await notes.load();
    if (await _settings.exists()) {
      try {
        final j = jsonDecode(await _settings.readAsString()) as Map;
        _onlineMeanings = j['onlineMeanings'] != false;
        _focusMode = j['focusMode'] == true;
        _paperMode = j['paperMode'] == true;
        _columns = j['columns'] as int? ?? 0;
        _shelfRows = j['shelfRows'] as int? ?? 0;
        _sort = ShelfSort.values.firstWhere(
          (v) => v.name == j['sort'],
          orElse: () => ShelfSort.recent,
        );
        _provider = AiProvider.values.firstWhere(
          (v) => v.name == j['aiProvider'],
          orElse: () => AiProvider.claude,
        );
        _models.addAll({
          if (j['aiModel'] is String) 'claude': j['aiModel'] as String,
          ...?(j['aiModels'] as Map?)?.cast<String, String>(),
        });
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
    for (final f in [
      pdfOf(book),
      coverOf(book),
      ...BookFiles(root, book.id).all,
    ]) {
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
