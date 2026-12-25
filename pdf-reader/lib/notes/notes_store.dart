import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'notes.dart';

/// Bookmarks, highlights and dictionary words, kept in one file.
class NotesStore extends ChangeNotifier {
  NotesStore(this.root);

  final Directory root;
  final Map<String, List<Bookmark>> _bookmarks = {};
  final Map<String, List<Highlight>> _highlights = {};
  final List<SavedWord> _words = [];
  Future<void> _writes = Future.value();

  File get _file => File(p.join(root.path, 'notes.json'));

  Future<void> load() async {
    if (!await _file.exists()) return;
    try {
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      Map<String, List<T>> byBook<T>(
              String key, T Function(Map<String, dynamic>) read) =>
          {
            for (final e in (j[key] as Map<String, dynamic>).entries)
              e.key: [
                for (final v in e.value as List) read(v as Map<String, dynamic>)
              ],
          };
      _bookmarks
        ..clear()
        ..addAll(byBook('bookmarks', Bookmark.fromJson));
      _highlights
        ..clear()
        ..addAll(byBook('highlights', Highlight.fromJson));
      _words
        ..clear()
        ..addAll([
          for (final w in j['words'] as List)
            SavedWord.fromJson(w as Map<String, dynamic>)
        ]);
    } catch (_) {
      // Keep the unreadable file for recovery instead of overwriting it.
      await _file.rename('${_file.path}.damaged');
    }
    notifyListeners();
  }

  List<Bookmark> bookmarks(String bookId) =>
      [...?_bookmarks[bookId]]..sort((a, b) => a.page.compareTo(b.page));

  bool isBookmarked(String bookId, int page) =>
      _bookmarks[bookId]?.any((b) => b.page == page) ?? false;

  Future<void> toggleBookmark(String bookId, int page) {
    final list = _bookmarks.putIfAbsent(bookId, () => []);
    if (isBookmarked(bookId, page)) {
      list.removeWhere((b) => b.page == page);
    } else {
      list.add(Bookmark(page: page));
    }
    return _save();
  }

  List<Highlight> highlights(String bookId) => [...?_highlights[bookId]]
    ..sort((a, b) =>
        a.page != b.page ? a.page - b.page : a.start.compareTo(b.start));

  /// Adds a highlight, replacing any that it covers or overlaps.
  Future<void> addHighlight(String bookId, Highlight h) {
    _highlights.putIfAbsent(bookId, () => [])
      ..removeWhere(
          (o) => o.page == h.page && o.start < h.end && h.start < o.end)
      ..add(h);
    return _save();
  }

  Future<void> removeHighlight(String bookId, Highlight h) {
    _highlights[bookId]?.removeWhere((o) => o.id == h.id);
    return _save();
  }

  /// Every saved word, or one book's, in alphabetical order.
  List<SavedWord> words({String? bookId}) => [
        for (final w in _words)
          if (bookId == null || w.bookId == bookId) w
      ]..sort((a, b) => a.word.compareTo(b.word));

  bool hasWord(String bookId, String word) =>
      _words.any((w) => w.bookId == bookId && w.word == word);

  /// A book keeps one entry per word: the first place it was saved from.
  Future<void> saveWord(SavedWord word) {
    if (hasWord(word.bookId, word.word)) return Future.value();
    _words.add(word);
    return _save();
  }

  Future<void> removeWord(SavedWord word) {
    _words.remove(word);
    return _save();
  }

  Future<void> renameBook(String bookId, String title) {
    for (final w in _words) {
      if (w.bookId == bookId) w.bookTitle = title;
    }
    return _save();
  }

  /// Bookmarks and highlights go with the book; dictionary words stay.
  Future<void> forgetBook(String bookId) {
    _bookmarks.remove(bookId);
    _highlights.remove(bookId);
    return _save();
  }

  Future<void> _save() {
    notifyListeners();
    return _writes = _writes.then((_) async {
      Map<String, dynamic> encode(Map<String, List<dynamic>> m) => {
            for (final e in m.entries)
              e.key: [for (final v in e.value) v.toJson()],
          };
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode({
        'bookmarks': encode(_bookmarks),
        'highlights': encode(_highlights),
        'words': [for (final w in _words) w.toJson()],
      }));
      await tmp.rename(_file.path);
    });
  }
}
