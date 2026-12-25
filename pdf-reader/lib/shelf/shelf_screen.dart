import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import '../library/pdf_source.dart';
import '../notes/notes_screen.dart';
import '../reader/reader_screen.dart';
import 'dictionary_screen.dart';

/// Home: books standing on quiet ledges.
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

  void _menu(Object choice) {
    if (choice is ShelfSort) {
      store.sort = choice;
    } else {
      showLicensePage(context: context, applicationName: 'Pagely');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 24,
        scrolledUnderElevation: 0,
        title: const Text('Library',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w300)),
        actions: [
          if (_importing)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 1.5)),
            )
          else
            IconButton(
              tooltip: 'Add PDF',
              icon: const Icon(Icons.add),
              onPressed: _import,
            ),
          IconButton(
            tooltip: 'My dictionary',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => DictionaryScreen(
                store: store,
                onOpen: (book, page) => _open(book, page: page),
              ),
            )),
          ),
          PopupMenuButton<Object>(
            icon: const Icon(Icons.more_horiz),
            tooltip: 'More',
            onSelected: _menu,
            itemBuilder: (_) => [
              for (final (sort, label) in const [
                (ShelfSort.recent, 'Recently read'),
                (ShelfSort.title, 'Title'),
                (ShelfSort.added, 'Date added'),
              ])
                CheckedPopupMenuItem<Object>(
                    value: sort,
                    checked: store.sort == sort,
                    child: Text(label)),
              const PopupMenuDivider(),
              const PopupMenuItem<Object>(
                  value: 'licences', child: Text('Licences')),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(listenable: store, builder: (_, _) => _shelves()),
    );
  }

  Widget _shelves() {
    final books = store.books;
    if (books.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('No books yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w300)),
          const SizedBox(height: 16),
          OutlinedButton(
              onPressed: _importing ? null : _import,
              child: const Text('Add PDF')),
        ]),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final columns = (box.maxWidth / 128).floor().clamp(2, 8);
      return ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemExtent: 204,
        itemCount: (books.length / columns).ceil(),
        itemBuilder: (context, row) => _Shelf(children: [
          for (var i = row * columns; i < (row + 1) * columns; i++)
            i < books.length
                ? _BookCover(
                    book: books[i],
                    store: store,
                    onTap: () => _open(books[i]),
                    onLongPress: () => _actions(books[i]),
                  )
                : null,
        ]),
      );
    });
  }
}

/// A row of books on a hairline ledge, their names beneath it.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.children});

  final List<_BookCover?> children;

  @override
  Widget build(BuildContext context) {
    Widget row(Widget? Function(_BookCover) part) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final child in children)
                Expanded(
                    child: child == null
                        ? const SizedBox()
                        : part(child) ?? const SizedBox()),
            ],
          ),
        );
    return Column(children: [
      Expanded(child: row((book) => book)),
      // The ledge: a line and the faint shadow under it.
      Container(
        height: 8,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0x26000000))),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x0F000000), Color(0x00000000)],
          ),
        ),
      ),
      SizedBox(
        height: 36,
        child: row((cover) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ExcludeSemantics(
                child: Text(cover.book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            )),
      ),
    ]);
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
    final plain = Container(
      color: const Color(0xFFEFEAE2),
      padding: const EdgeInsets.all(10),
      alignment: Alignment.center,
      child: Text(book.title,
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF4A423A), fontSize: 12)),
    );
    return Semantics(
      button: true,
      label: book.title,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: 96,
            height: 138,
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.all(Radius.circular(3)),
              boxShadow: [
                BoxShadow(
                    // Thrown sideways, so that the book sits on the ledge.
                    color: Color(0x29000000),
                    blurRadius: 8,
                    spreadRadius: -2,
                    offset: Offset(4, -1)),
              ],
            ),
            child: Stack(fit: StackFit.expand, children: [
              cover.existsSync()
                  ? Image.file(cover,
                      fit: BoxFit.cover, errorBuilder: (_, _, _) => plain)
                  : plain,
              if (book.progress > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(
                    value: book.progress,
                    minHeight: 2,
                    color: const Color(0xFF8A6F55),
                    backgroundColor: const Color(0x14000000),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
