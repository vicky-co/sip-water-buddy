import 'package:flutter/material.dart';

import 'notes.dart';
import 'notes_store.dart';

/// Everything marked in one book. Pops with the page to jump to.
class BookNotesScreen extends StatelessWidget {
  const BookNotesScreen({
    super.key,
    required this.notes,
    required this.bookId,
    required this.title,
    this.initialTab = 0,
  });

  final NotesStore notes;
  final String bookId, title;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, overflow: TextOverflow.ellipsis),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Highlights'),
              Tab(text: 'Bookmarks'),
              Tab(text: 'Dictionary'),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: notes,
          builder: (context, _) => TabBarView(
            children: [
              _highlights(context),
              _bookmarks(context),
              WordList(
                words: notes.words(bookId: bookId),
                empty:
                    'No words saved from this book yet.\n'
                    'Long-press a word while reading.',
                onOpen: (w) => Navigator.pop(context, w.page),
                onDelete: notes.removeWord,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _highlights(BuildContext context) {
    final items = notes.highlights(bookId);
    if (items.isEmpty) {
      return const _Empty(
        'No highlights yet.\nLong-press a word while reading, '
        'then drag to cover more.',
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final h = items[i];
        return ListTile(
          leading: Container(
            width: 6,
            height: 40,
            color: highlightColors[h.color],
          ),
          minLeadingWidth: 6,
          title: Text(h.text),
          subtitle: Text('Page ${h.page + 1}'),
          trailing: IconButton(
            tooltip: 'Remove highlight',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => notes.removeHighlight(bookId, h),
          ),
          onTap: () => Navigator.pop(context, h.page),
        );
      },
    );
  }

  Widget _bookmarks(BuildContext context) {
    final items = notes.bookmarks(bookId);
    if (items.isEmpty) {
      return const _Empty(
        'No bookmarks yet.\n'
        'Tap the middle of a page, then the ribbon.',
      );
    }
    return ListView(
      children: [
        for (final b in items)
          ListTile(
            leading: const Icon(Icons.bookmark, color: Color(0xFFD84B3A)),
            title: Text('Page ${b.page + 1}'),
            trailing: IconButton(
              tooltip: 'Remove bookmark',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => notes.toggleBookmark(bookId, b.page),
            ),
            onTap: () => Navigator.pop(context, b.page),
          ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );
}

/// Saved words with their meanings and where they came from.
class WordList extends StatelessWidget {
  const WordList({
    super.key,
    required this.words,
    required this.empty,
    required this.onDelete,
    this.onOpen,
    this.showBook = false,
  });

  final List<SavedWord> words;
  final String empty;
  final ValueChanged<SavedWord> onDelete;
  final ValueChanged<SavedWord>? onOpen;
  final bool showBook;

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return _Empty(empty);
    return ListView.builder(
      itemCount: words.length,
      itemBuilder: (context, i) {
        final w = words[i];
        final source = showBook
            ? '${w.bookTitle} \u00b7 page ${w.page + 1}'
            : 'Page ${w.page + 1}';
        return ExpansionTile(
          key: ValueKey('${w.bookId}/${w.word}'),
          title: Text(
            w.word,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(source),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          children: [
            if (w.meanings.isEmpty) const Text('No meaning found.'),
            for (final m in w.meanings)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(m),
              ),
            if (w.context.isNotEmpty)
              Text(
                w.context,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (onOpen != null)
                  TextButton(
                    onPressed: () => onOpen!(w),
                    child: const Text('Go to page'),
                  ),
                TextButton(
                  onPressed: () => onDelete(w),
                  child: const Text('Delete'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
