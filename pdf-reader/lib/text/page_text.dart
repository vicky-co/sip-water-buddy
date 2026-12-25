import 'dart:math' as math;
import 'dart:ui';

/// Where a page of shape [page] sits inside a sheet of shape [sheet] (both
/// width / height), as fractions of the sheet: centred, never stretched.
Rect fitInSheet(double page, double sheet) => page > sheet
    ? Rect.fromLTWH(0, (1 - sheet / page) / 2, 1, sheet / page)
    : Rect.fromLTWH((1 - page / sheet) / 2, 0, page / sheet, 1);

/// The text of one page with where each character sits, as fractions of the
/// page (0..1 from the top left).
class PageText {
  PageText(this.text, this.boxes) : assert(text.length == boxes.length);

  final String text;
  final List<Rect> boxes;

  static final _wordChar =
      RegExp(r"[\p{L}\p{M}\p{N}'\u2019-]", unicode: true);

  bool _isWord(int i) => _wordChar.hasMatch(text[i]) && !boxes[i].isEmpty;

  /// The character under [p], or the closest one within [slack].
  int? charAt(Offset p, {double slack = 0.02}) {
    int? best;
    var bestDistance = slack;
    for (var i = 0; i < boxes.length; i++) {
      final b = boxes[i];
      if (b.isEmpty || text[i].trim().isEmpty) continue;
      final dx = math.max(0.0, math.max(b.left - p.dx, p.dx - b.right));
      final dy = math.max(0.0, math.max(b.top - p.dy, p.dy - b.bottom));
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance == 0) return i;
      if (distance <= bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// The half-open character range of the word containing [index].
  (int, int) wordAt(int index) {
    var start = index, end = index + 1;
    if (_isWord(index)) {
      while (start > 0 && _isWord(start - 1)) {
        start--;
      }
      while (end < text.length && _isWord(end)) {
        end++;
      }
    }
    return (start, end);
  }

  /// One rectangle per line covered by the range.
  List<Rect> rectsFor(int start, int end) {
    final lines = <Rect>[];
    for (var i = start; i < end; i++) {
      final b = boxes[i];
      if (b.isEmpty) continue;
      if (lines.isNotEmpty) {
        final line = lines.last;
        final overlap =
            math.min(line.bottom, b.bottom) - math.max(line.top, b.top);
        // Same line, and not across a wide gap such as between columns.
        if (overlap > math.min(line.height, b.height) * 0.5 &&
            b.left - line.right < line.height * 3 &&
            b.right > line.left) {
          lines.last = line.expandToInclude(b);
          continue;
        }
      }
      lines.add(b);
    }
    return lines;
  }

  /// The selected characters as running text.
  String textFor(int start, int end) => text
      .substring(start, end)
      .replaceAll(RegExp(r'-\r?\n'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The words around the range, kept with a saved word as its context.
  String contextFor(int start, int end) {
    final from = math.max(0, start - 60), to = math.min(text.length, end + 60);
    var snippet = textFor(from, to);
    if (from > 0) snippet = '\u2026${snippet.replaceFirst(RegExp(r'^\S*\s'), '')}';
    if (to < text.length) {
      snippet = '${snippet.replaceFirst(RegExp(r'\s\S*$'), '')}\u2026';
    }
    return snippet;
  }
}
