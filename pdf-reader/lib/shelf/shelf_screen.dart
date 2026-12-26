import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import '../library/pdf_source.dart';
import '../notes/notes_screen.dart';
import '../reader/reader_screen.dart';
import 'bookcase.dart';
import 'dictionary_screen.dart';

/// Home: books standing in a walnut bookcase.
class ShelfScreen extends StatefulWidget {
  const ShelfScreen({super.key, required this.store});

  final LibraryStore store;

  @override
  State<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends State<ShelfScreen> {
  bool _importing = false;
  Wood? _wood;
  int _columns = 3, _rows = 3; // as last laid out
  LibraryStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    Wood.load().then((wood) {
      if (mounted) setState(() => _wood = wood);
    });
  }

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
        book.pageCount = await makeCover(
          store.pdfOf(book),
          store.coverOf(book),
        );
        await store.save();
      } catch (_) {
        if (book != null) await store.remove(book);
        failed.add(file.name);
      }
    }
    if (!mounted) return;
    setState(() => _importing = false);
    if (failed.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not add: ${failed.join(', ')}')),
      );
    }
  }

  Future<void> _open(Book book, {int? page}) async {
    if (page != null) book.page = page;
    book.opened = DateTime.now();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderScreen(store: store, book: book),
      ),
    );
    await store.save();
  }

  Future<void> _actions(Book book) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'notes') {
      final page = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => BookNotesScreen(
            notes: store.notes,
            bookId: book.id,
            title: book.title,
          ),
        ),
      );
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
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, text.trim()),
              child: const Text('Save'),
            ),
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
            'bookmarks. Your original file and saved words stay.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (sure == true) await store.remove(book);
    }
  }

  void _menu(Object choice) {
    if (choice is ShelfSort) {
      store.sort = choice;
    } else if (choice == 'layout') {
      _chooseLayout();
    } else {
      showLicensePage(context: context, applicationName: 'Pagely');
    }
  }

  /// Books across and shelves down, changed while the case is in view.
  Future<void> _chooseLayout() {
    return showModalBottomSheet<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (context) => SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            Widget stepper(
              String label,
              int chosen,
              int shown,
              int max,
              void Function(int) set,
            ) {
              final value = chosen == 0 ? shown : chosen;
              return ListTile(
                title: Text(label),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Fewer: $label',
                      icon: const Icon(Icons.remove),
                      onPressed: value > 2 ? () => set(value - 1) : null,
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        chosen == 0 ? 'Auto' : '$value',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: 'More: $label',
                      icon: const Icon(Icons.add),
                      onPressed: value < max ? () => set(value + 1) : null,
                    ),
                  ],
                ),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                stepper(
                  'Books per row',
                  store.columns,
                  _columns,
                  8,
                  (v) => store.setShelfLayout(v, store.shelfRows),
                ),
                stepper(
                  'Shelves on screen',
                  store.shelfRows,
                  _rows,
                  6,
                  (v) => store.setShelfLayout(store.columns, v),
                ),
                TextButton(
                  onPressed: () => store.setShelfLayout(0, 0),
                  child: const Text('Automatic'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TopBoard(
        wood: _wood,
        title: 'Library',
        actions: [
          if (_importing)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: lettering,
                ),
              ),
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
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DictionaryScreen(
                  store: store,
                  onOpen: (book, page) => _open(book, page: page),
                ),
              ),
            ),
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
                  child: Text(label),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem<Object>(
                value: 'layout',
                child: Text('Shelf size'),
              ),
              const PopupMenuItem<Object>(
                value: 'licences',
                child: Text('Licences'),
              ),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(listenable: store, builder: (_, _) => _shelves()),
    );
  }

  Widget _shelves() {
    final books = store.books;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = _columns = store.columns > 0
            ? store.columns
            : ((box.maxWidth - 2 * bookcaseSide) / 118).floor().clamp(2, 8);
        final onScreen = _rows = store.shelfRows > 0
            ? store.shelfRows
            : (box.maxHeight / bookcaseRowHeight).round().clamp(2, 6);
        final rowHeight = store.shelfRows > 0
            ? box.maxHeight / onScreen
            : bookcaseRowHeight;
        // The case reaches the bottom of the screen however few the books.
        final rows = math.max(
          (books.length / columns).ceil(),
          (box.maxHeight / rowHeight).ceil(),
        );
        return Stack(
          children: [
            ListView.builder(
              padding: EdgeInsets.zero,
              itemExtent: rowHeight,
              itemCount: rows,
              itemBuilder: (context, row) => _Shelf(
                row: row,
                wood: _wood,
                children: [
                  for (var i = row * columns; i < (row + 1) * columns; i++)
                    i < books.length
                        ? _BookCover(
                            book: books[i],
                            store: store,
                            onTap: () => _open(books[i]),
                            onLongPress: () => _actions(books[i]),
                          )
                        : null,
                ],
              ),
            ),
            if (books.isEmpty)
              Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 20,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'No books yet',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w300,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _importing ? null : _import,
                          child: const Text('Add PDF'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A compartment of books, each named on the shelf's front edge.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.row, required this.wood, required this.children});

  final Wood? wood;

  final int row;
  final List<_BookCover?> children;

  @override
  Widget build(BuildContext context) {
    Widget across(Widget Function(_BookCover) part) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: bookcaseSide + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children)
            Expanded(child: child == null ? const SizedBox() : part(child)),
        ],
      ),
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: CompartmentPainter(row, wood),
        child: Column(
          children: [
            // Books grow or shrink to fill their place on the shelf.
            Expanded(
              child: across(
                (book) => Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                  child: FittedBox(
                    alignment: Alignment.bottomCenter,
                    child: book,
                  ),
                ),
              ),
            ),
            // Books stand a little way back from the edge.
            const SizedBox(height: 5),
            SizedBox(
              height: shelfFront,
              child: Center(
                child: across(
                  (cover) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: ExcludeSemantics(
                      child: Text(
                        cover.book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFEAD7BD),
                          shadows: [
                            Shadow(color: Color(0xE6000000), blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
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

  static const _width = 94.0, _height = 136.0, _thick = 6.0;

  @override
  Widget build(BuildContext context) {
    final cover = store.coverOf(book);
    final plain = Container(
      color: const Color(0xFFEFEAE2),
      padding: const EdgeInsets.all(10),
      alignment: Alignment.center,
      child: Text(
        book.title,
        maxLines: 5,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFF4A423A), fontSize: 12),
      ),
    );
    return Semantics(
      button: true,
      label: book.title,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: _width + _thick,
            height: _height + _thick,
            child: Stack(
              children: [
                // The shadow where it meets the shelf and leans on the back.
                const Positioned(
                  left: 2,
                  right: 0,
                  top: _thick,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x99000000),
                          blurRadius: 9,
                          offset: Offset(6, -1),
                        ),
                      ],
                    ),
                  ),
                ),
                // The pages, seen past the front cover, and the back cover.
                Positioned.fill(
                  child: CustomPaint(painter: const _PagesPainter()),
                ),
                Positioned(
                  left: 0,
                  bottom: 0,
                  width: _width,
                  height: _height,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(2),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        cover.existsSync()
                            ? Image.file(
                                cover,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => plain,
                              )
                            : plain,
                        // The hinge by the spine.
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              stops: [0, 0.035, 0.06, 0.085, 0.14, 1],
                              colors: [
                                Color(0x66000000),
                                Color(0x40FFFFFF),
                                Color(0x26FFFFFF),
                                Color(0x40000000),
                                Color(0x00000000),
                                Color(0x1A000000),
                              ],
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
                              minHeight: 3,
                              color: const Color(0xFFB5432F),
                              backgroundColor: const Color(0x40000000),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The thickness of a book: its page edges above and to the right.
class _PagesPainter extends CustomPainter {
  const _PagesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const t = _BookCover._thick;
    const w = _BookCover._width;
    final h = size.height;
    final pages = Path()
      ..moveTo(0, t)
      ..lineTo(t, 1)
      ..lineTo(w + t - 1, 1)
      ..lineTo(w + t - 1, h - t)
      ..lineTo(w, h)
      ..lineTo(w, t)
      ..close();
    canvas.drawPath(pages, Paint()..color = const Color(0xFFF3ECDD));
    final line = Paint()
      ..color = const Color(0x33806A4A)
      ..strokeWidth = 0.6;
    for (var d = 1.5; d < t; d += 1.5) {
      canvas.drawLine(Offset(d, t - d), Offset(w + d, t - d), line);
      canvas.drawLine(Offset(w + d, t - d), Offset(w + d, h - d), line);
    }
  }

  @override
  bool shouldRepaint(_PagesPainter old) => false;
}
