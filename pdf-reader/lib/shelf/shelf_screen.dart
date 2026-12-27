import 'dart:async';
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
  final Set<String> _selected = {}; // ids; selecting while not empty

  final _scroll = ScrollController();
  final _caseKey = GlobalKey();
  Timer? _autoScroll;
  double? _dragY;

  bool get _selecting => _selected.isNotEmpty;
  List<Book> get _chosen => [
    for (final b in store.books)
      if (_selected.contains(b.id)) b,
  ];

  void _toggle(Book book) => setState(() {
    if (!_selected.remove(book.id)) _selected.add(book.id);
  });

  /// What a drag of [book] carries: the selection, if it is part of it.
  List<Book> _carried(Book book) =>
      _selected.contains(book.id) ? _chosen : [book];

  /// Scrolls the case while a book is held near its top or bottom.
  void _dragTo(double y) {
    _dragY = y;
    _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      final box = _caseKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !_scroll.hasClients) return;
      final at = box.globalToLocal(Offset(0, _dragY!)).dy;
      final step = at < 80 ? -9.0 : (at > box.size.height - 80 ? 9.0 : 0.0);
      if (step == 0) return;
      _scroll.jumpTo(
        (_scroll.offset + step).clamp(0, _scroll.position.maxScrollExtent),
      );
    });
  }

  void _dragDone() {
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  @override
  void dispose() {
    _autoScroll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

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

  Future<void> _actOn(String action) async {
    final chosen = _chosen;
    if (chosen.isEmpty) return;
    final book = chosen.first;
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
      if (mounted) setState(_selected.clear);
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
      final many = chosen.length > 1;
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            many ? 'Remove ${chosen.length} books?' : 'Remove this book?',
          ),
          content: Text(
            many
                ? 'The copies inside the app are deleted, with their '
                      'highlights and bookmarks. Your original files and saved '
                      'words stay.'
                : 'The copy inside the app is deleted, with its highlights and '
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
      if (sure != true) return;
      for (final b in chosen) {
        await store.remove(b);
      }
    }
    if (mounted) setState(_selected.clear);
  }

  void _menu(Object choice) {
    if (choice is ShelfSort) {
      store.sort = choice;
    } else if (choice == 'layout') {
      _chooseLayout();
    } else {
      showLicensePage(context: context, applicationName: 'Emberleaf');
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
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selected.clear);
      },
      child: Scaffold(
        appBar: TopBoard(
          wood: _wood,
          title: _selecting ? '${_selected.length} selected' : 'Library',
          actions: _selecting ? _selectionActions() : _shelfActions(),
        ),
        body: ListenableBuilder(
          listenable: store,
          builder: (_, _) => _shelves(),
        ),
      ),
    );
  }

  List<Widget> _selectionActions() {
    Widget button(String tooltip, IconData icon, VoidCallback onPressed) =>
        IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed);
    return [
      button(
        'Select all',
        Icons.select_all,
        () => setState(() => _selected.addAll(store.books.map((b) => b.id))),
      ),
      if (_selected.length == 1) ...[
        button(
          'Highlights, bookmarks, words',
          Icons.format_quote,
          () => _actOn('notes'),
        ),
        button('Rename', Icons.edit_outlined, () => _actOn('rename')),
      ],
      button('Remove from shelf', Icons.delete_outline, () => _actOn('delete')),
      button('Done', Icons.close, () => setState(_selected.clear)),
    ];
  }

  List<Widget> _shelfActions() => [
    if (_importing)
      const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: lettering),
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
          (ShelfSort.custom, 'My order'),
        ])
          CheckedPopupMenuItem<Object>(
            value: sort,
            checked: store.sort == sort,
            child: Text(label),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(value: 'layout', child: Text('Shelf size')),
        const PopupMenuItem<Object>(value: 'licences', child: Text('Licences')),
      ],
    ),
  ];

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
          key: _caseKey,
          children: [
            ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.zero,
              itemExtent: rowHeight,
              itemCount: rows,
              itemBuilder: (context, row) => _Shelf(
                row: row,
                wood: _wood,
                onDropAtEnd: store.move,
                children: [
                  for (var i = row * columns; i < (row + 1) * columns; i++)
                    i < books.length
                        ? _BookCover(
                            book: books[i],
                            store: store,
                            selected: _selected.contains(books[i].id),
                            onTap: () => _selecting
                                ? _toggle(books[i])
                                : _open(books[i]),
                            onToggle: () => _toggle(books[i]),
                            carried: () => _carried(books[i]),
                            onDrop: (moving) =>
                                store.move(moving, onto: books[i]),
                            onDrag: _dragTo,
                            onDragDone: _dragDone,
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

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.row,
    required this.wood,
    required this.onDropAtEnd,
    required this.children,
  });

  final void Function(List<Book>) onDropAtEnd;

  final Wood? wood;

  final int row;
  final List<_BookCover?> children;

  @override
  Widget build(BuildContext context) {
    Widget across(
      Widget Function(_BookCover) part, {
      Widget empty = const SizedBox(),
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: bookcaseSide + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children)
            Expanded(child: child == null ? empty : part(child)),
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
                // An empty place takes a book to the end.
                empty: DragTarget<List<Book>>(
                  onAcceptWithDetails: (d) => onDropAtEnd(d.data),
                  builder: (_, _, _) => const SizedBox.expand(),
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
    required this.selected,
    required this.onTap,
    required this.onToggle,
    required this.carried,
    required this.onDrop,
    required this.onDrag,
    required this.onDragDone,
  });

  final Book book;
  final LibraryStore store;
  final bool selected;
  final VoidCallback onTap, onToggle, onDragDone;
  final List<Book> Function() carried;
  final void Function(List<Book>) onDrop;
  final void Function(double y) onDrag;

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
    final visual = SizedBox(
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
          Positioned.fill(child: CustomPaint(painter: const _PagesPainter())),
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
    );
    return _Draggable(
      book: this,
      child: Semantics(
        button: true,
        selected: selected,
        label: book.title,
        child: GestureDetector(
          onTap: onTap,
          child: Stack(
            children: [
              visual,
              if (selected)
                const Positioned(
                  left: 0,
                  bottom: 0,
                  width: _width,
                  height: _height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0x40000000),
                      border: Border.fromBorderSide(
                        BorderSide(color: Color(0xFFE3C585), width: 3),
                      ),
                    ),
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: EdgeInsets.all(5),
                        child: Icon(
                          Icons.check_circle,
                          color: Color(0xFFF1D9A0),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Holding a book lifts it. Let go where it was, and it is selected; carry it
/// to another, and it takes that place.
class _Draggable extends StatefulWidget {
  const _Draggable({required this.book, required this.child});

  final _BookCover book;
  final Widget child;

  @override
  State<_Draggable> createState() => _DraggableState();
}

class _DraggableState extends State<_Draggable> {
  double _travel = 0;

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final count = book.selected ? book.carried().length : 1;
    return DragTarget<List<Book>>(
      onAcceptWithDetails: (d) => book.onDrop(d.data),
      builder: (context, over, _) => LongPressDraggable<List<Book>>(
        data: book.carried(),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () => _travel = 0,
        onDragUpdate: (d) {
          _travel += d.delta.distance;
          if (_travel > 12) book.onDrag(d.globalPosition.dy);
        },
        onDragEnd: (_) {
          book.onDragDone();
          if (_travel <= 12) book.onToggle();
        },
        feedback: FractionalTranslation(
          translation: const Offset(-0.5, -0.8),
          child: Material(
            type: MaterialType.transparency,
            child: Badge(
              isLabelVisible: count > 1,
              label: Text('$count'),
              child: Opacity(opacity: 0.9, child: widget.child),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: widget.child),
        // The book under a carried one steps back to show where it will go.
        child: AnimatedScale(
          scale: over.any((b) => !(b?.contains(book.book) ?? true)) ? 0.9 : 1,
          duration: const Duration(milliseconds: 120),
          child: widget.child,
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
