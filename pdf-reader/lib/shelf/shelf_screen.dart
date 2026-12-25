import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import '../library/pdf_source.dart';
import '../notes/notes_screen.dart';
import '../reader/reader_screen.dart';
import 'dictionary_screen.dart';

/// Home: books standing on wooden shelves.
class ShelfScreen extends StatefulWidget {
  const ShelfScreen({super.key, required this.store});

  final LibraryStore store;

  @override
  State<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends State<ShelfScreen> {
  bool _importing = false;
  LibraryStore get store => widget.store;

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (files.isEmpty || !mounted) return;
    setState(() => _importing = true);
    final failed = <String>[];
    for (final file in files) {
      final path = file.path;
      if (path == null) {
        failed.add(file.name);
        continue;
      }
      Book? book;
      try {
        book = await store.add(path, name: file.name);
        book.pageCount =
            await makeCover(store.pdfOf(book), store.coverOf(book));
        await store.save();
      } catch (_) {
        if (book != null) await store.remove(book);
        failed.add(file.name);
      }
    }
    if (!mounted) return;
    setState(() => _importing = false);
    if (failed.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Could not add: ${failed.join(', ')}'),
      ));
    }
  }

  Future<void> _open(Book book, {int? page}) async {
    if (page != null) book.page = page;
    book.opened = DateTime.now();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReaderScreen(store: store, book: book),
    ));
    await store.save();
  }

  Future<void> _actions(Book book) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(book.title, maxLines: 2)),
          for (final (id, icon, label) in [
            ('notes', Icons.format_quote, 'Highlights, bookmarks, words'),
            ('rename', Icons.edit_outlined, 'Rename'),
            ('delete', Icons.delete_outline, 'Remove from shelf'),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop(context, id),
            ),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'notes') {
      final page = await Navigator.of(context).push<int>(MaterialPageRoute(
        builder: (_) => BookNotesScreen(
            notes: store.notes, bookId: book.id, title: book.title),
      ));
      if (page != null && mounted) await _open(book, page: page);
    } else if (action == 'rename') {
      var text = book.title;
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Rename'),
          content: TextFormField(
            initialValue: book.title,
            autofocus: true,
            onChanged: (v) => text = v,
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.pop(context, text.trim()),
                child: const Text('Save')),
          ],
        ),
      );
      if (name != null && name.isNotEmpty) {
        book.title = name;
        await store.save();
        await store.notes.renameBook(book.id, name);
      }
    } else {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remove this book?'),
          content: const Text(
              'The copy inside the app is deleted, with its highlights and '
              'bookmarks. Your original file and saved words stay.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Remove')),
          ],
        ),
      );
      if (sure == true) await store.remove(book);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF5A3A22),
      appBar: AppBar(
        backgroundColor: const Color(0xFF3E2616),
        foregroundColor: const Color(0xFFF6E7CF),
        title: const Text('Bookshelf'),
        actions: [
          IconButton(
            tooltip: 'My dictionary',
            icon: const Icon(Icons.menu_book),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => DictionaryScreen(
                store: store,
                onOpen: (book, page) => _open(book, page: page),
              ),
            )),
          ),
          IconButton(
            tooltip: 'Licences',
            icon: const Icon(Icons.info_outline),
            onPressed: () =>
                showLicensePage(context: context, applicationName: 'Pagely'),
          ),
          PopupMenuButton<ShelfSort>(
            icon: const Icon(Icons.sort),
            tooltip: 'Sort',
            initialValue: store.sort,
            onSelected: (v) => store.sort = v,
            itemBuilder: (_) => const [
              PopupMenuItem(
                  value: ShelfSort.recent, child: Text('Recently read')),
              PopupMenuItem(value: ShelfSort.title, child: Text('Title')),
              PopupMenuItem(value: ShelfSort.added, child: Text('Date added')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importing ? null : _import,
        icon: _importing
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add),
        label: const Text('Add PDF'),
      ),
      body: ListenableBuilder(listenable: store, builder: (_, _) => _shelves()),
    );
  }

  Widget _shelves() {
    final books = store.books;
    return LayoutBuilder(builder: (context, box) {
      final columns = (box.maxWidth / 128).floor().clamp(2, 8);
      const rowHeight = 190.0;
      final filled = (books.length / columns).ceil();
      final rows = filled > (box.maxHeight / rowHeight).ceil()
          ? filled
          : (box.maxHeight / rowHeight).ceil();
      return Stack(children: [
        ListView.builder(
          padding: EdgeInsets.zero,
          itemExtent: rowHeight,
          itemCount: rows,
          itemBuilder: (context, row) => _Shelf(children: [
            for (var i = row * columns; i < (row + 1) * columns; i++)
              Expanded(
                child: i < books.length
                    ? _BookCover(
                        book: books[i],
                        store: store,
                        onTap: () => _open(books[i]),
                        onLongPress: () => _actions(books[i]),
                      )
                    : const SizedBox(),
              ),
          ]),
        ),
        if (books.isEmpty)
          const Center(
            child: Text(
              'Your shelf is empty.\nTap "Add PDF" to place a book on it.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFF6E7CF), fontSize: 16),
            ),
          ),
      ]);
    });
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      // Shadow under the shelf above, fading into the back panel.
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2E1C10), Color(0xFF5A3A22), Color(0xFF66432A)],
          stops: [0, 0.3, 1],
        ),
      ),
      child: Column(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: children,
            ),
          ),
        ),
        // The plank: lit top surface, then its front edge.
        Container(height: 7, color: const Color(0xFFC08A55)),
        Container(
          height: 15,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF9A6738), Color(0xFF6B4324)],
            ),
            boxShadow: [BoxShadow(blurRadius: 8, offset: Offset(0, 5))],
          ),
        ),
      ]),
    );
  }
}

class _BookCover extends StatelessWidget {
  const _BookCover({
    required this.book,
    required this.store,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final LibraryStore store;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final cover = store.coverOf(book);
    final title = Container(
      width: 92,
      height: 132,
      color: const Color(0xFFE9DFC8),
      padding: const EdgeInsets.all(8),
      alignment: Alignment.center,
      child: Text(book.title,
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF3E2616), fontSize: 12)),
    );
    return Semantics(
      button: true,
      label: book.title,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: DecoratedBox(
              decoration: const BoxDecoration(boxShadow: [
                BoxShadow(
                    color: Color(0x99000000),
                    blurRadius: 7,
                    offset: Offset(4, 0)),
              ]),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxHeight: 148, maxWidth: 108),
                child: Stack(children: [
                  cover.existsSync()
                      ? Image.file(cover,
                          width: 92,
                          height: 132,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => title)
                      : title,
                  // Light catching the spine.
                  const Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 9,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Color(0x55000000),
                          Color(0x44FFFFFF),
                          Color(0x00000000),
                        ]),
                      ),
                    ),
                  ),
                  if (book.progress > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: book.progress,
                        minHeight: 4,
                        color: const Color(0xFFD84B3A),
                        backgroundColor: const Color(0x66000000),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
