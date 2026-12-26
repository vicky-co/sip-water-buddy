import 'package:flutter/material.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import '../notes/notes_screen.dart';

/// The words saved from every book.
class DictionaryScreen extends StatefulWidget {
  const DictionaryScreen({
    super.key,
    required this.store,
    required this.onOpen,
  });

  final LibraryStore store;
  final void Function(Book book, int page) onOpen;

  @override
  State<DictionaryScreen> createState() => _DictionaryScreenState();
}

class _DictionaryScreenState extends State<DictionaryScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final notes = widget.store.notes;
    return Scaffold(
      appBar: AppBar(title: const Text('My dictionary')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search saved words or book titles',
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          ListenableBuilder(
            listenable: widget.store,
            builder: (context, _) => SwitchListTile(
              title: const Text('Look up missing words online'),
              subtitle: const Text(
                'Sends only the word to Wiktionary, and only '
                'when the built-in dictionary has no meaning.',
              ),
              value: widget.store.onlineMeanings,
              onChanged: widget.store.setOnlineMeanings,
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: notes,
              builder: (context, _) => WordList(
                words: [
                  for (final w in notes.words())
                    if (w.word.contains(_query) ||
                        w.bookTitle.toLowerCase().contains(_query))
                      w,
                ],
                empty: _query.isEmpty
                    ? 'No saved words yet.\nLong-press a word while reading.'
                    : 'Nothing matches.',
                showBook: true,
                onDelete: notes.removeWord,
                onOpen: (w) {
                  final book = widget.store.books
                      .where((b) => b.id == w.bookId)
                      .firstOrNull;
                  if (book != null) {
                    widget.onOpen(book, w.page);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('That book is no longer on the shelf.'),
                      ),
                    );
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
