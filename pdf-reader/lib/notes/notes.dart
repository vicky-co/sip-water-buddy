import 'dart:ui';

class Bookmark {
  Bookmark({required this.page, DateTime? added})
      : added = added ?? DateTime.now();

  factory Bookmark.fromJson(Map<String, dynamic> j) => Bookmark(
      page: j['page'] as int, added: DateTime.tryParse(j['added'] as String));

  final int page;
  final DateTime added;

  Map<String, dynamic> toJson() =>
      {'page': page, 'added': added.toIso8601String()};
}

const highlightColors = [
  Color(0xFFFFE45C), // yellow
  Color(0xFF9BE58B), // green
  Color(0xFF8FD3FF), // blue
  Color(0xFFFFA8C8), // pink
];

class Highlight {
  Highlight({
    required this.id,
    required this.page,
    required this.start,
    required this.end,
    required this.text,
    required this.rects,
    this.color = 0,
    DateTime? added,
  }) : added = added ?? DateTime.now();

  factory Highlight.fromJson(Map<String, dynamic> j) => Highlight(
        id: j['id'] as String,
        page: j['page'] as int,
        start: j['start'] as int,
        end: j['end'] as int,
        text: j['text'] as String,
        color: j['color'] as int? ?? 0,
        rects: [
          for (final r in j['rects'] as List)
            Rect.fromLTRB(
              (r[0] as num).toDouble(),
              (r[1] as num).toDouble(),
              (r[2] as num).toDouble(),
              (r[3] as num).toDouble(),
            ),
        ],
        added: DateTime.tryParse(j['added'] as String),
      );

  final String id;
  final int page, start, end;
  final String text;
  final List<Rect> rects; // fractions of the page
  int color;
  final DateTime added;

  Map<String, dynamic> toJson() => {
        'id': id,
        'page': page,
        'start': start,
        'end': end,
        'text': text,
        'color': color,
        'rects': [
          for (final r in rects) [r.left, r.top, r.right, r.bottom],
        ],
        'added': added.toIso8601String(),
      };
}

/// A dictionary word, with where it was found. It carries the book's title so
/// that it still reads correctly after the book leaves the shelf.
class SavedWord {
  SavedWord({
    required this.word,
    required this.meanings,
    required this.bookId,
    required this.bookTitle,
    required this.page,
    this.context = '',
    DateTime? added,
  }) : added = added ?? DateTime.now();

  factory SavedWord.fromJson(Map<String, dynamic> j) => SavedWord(
        word: j['word'] as String,
        meanings: (j['meanings'] as List).cast<String>(),
        bookId: j['bookId'] as String,
        bookTitle: j['bookTitle'] as String,
        page: j['page'] as int,
        context: j['context'] as String? ?? '',
        added: DateTime.tryParse(j['added'] as String),
      );

  final String word;
  final List<String> meanings; // "noun: ..." lines
  final String bookId;
  String bookTitle;
  final int page;
  final String context;
  final DateTime added;

  Map<String, dynamic> toJson() => {
        'word': word,
        'meanings': meanings,
        'bookId': bookId,
        'bookTitle': bookTitle,
        'page': page,
        'context': context,
        'added': added.toIso8601String(),
      };
}
