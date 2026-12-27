import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/chat_screen.dart';
import '../ai/floating_window.dart';
import '../dictionary/dictionary.dart';
import '../library/book.dart';
import '../library/library_store.dart';
import '../library/pdf_source.dart';
import '../notes/notes.dart';
import '../notes/notes_screen.dart';
import '../notes/notes_store.dart';
import '../text/page_text.dart';
import 'page_turner.dart';
import 'reading_modes.dart';
import 'selection_layer.dart';

final _dictionary = Dictionary();

class _Selection {
  _Selection(this.page, this.text, this.start, this.end)
    : anchor = (start, end);
  final int page;
  final PageText text;
  int start, end;
  final (int, int) anchor; // the word first pressed
}

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.store, required this.book});

  final LibraryStore store;
  final Book book;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _turner = GlobalKey<PageTurnerState>();
  final _zoom = TransformationController();
  final Map<int, ui.Image> _pages = {};
  final Set<int> _loading = {};
  PdfSource? _pdf;
  ui.FragmentShader? _shader;
  Object? _error;
  bool _chrome = false;
  bool _zoomed = false;
  Size _target = Size.zero; // pixels one page is rendered at
  final Map<int, ui.Image> _marked = {}; // pages with highlights painted on
  final Map<int, Future<PageText?>> _texts = {};
  _Selection? _selection;
  Future<List<Entry>>? _meaning;
  bool _reopenMeaning = false; // a handle drag closed an open meaning
  int _press = 0; // drops a long press that was superseded while loading

  Timer? _reading; // counts a page as read once it has stayed on screen
  int? _timedPage;

  bool _asking = false; // the AI window is open
  String? _quote; // what it was opened to ask about
  final _window = GlobalKey<FloatingWindowState>();
  final _chat = GlobalKey<ChatScreenState>();

  NotesStore get notes => widget.store.notes;

  void _timeReading(bool two) {
    if (_timedPage == book.page) return;
    _timedPage = book.page;
    _reading?.cancel();
    final shown = [
      book.page,
      if (two && book.page > 0 && book.page + 1 < book.pageCount) book.page + 1,
    ];
    _reading = Timer(const Duration(seconds: 2), () {
      final before = book.read.length;
      book.read.addAll(shown);
      if (book.read.length != before) widget.store.save();
    });
  }

  /// Opens the AI window over the page, or brings it back.
  void _askAi([String? selection]) {
    _clearSelection();
    book.read.add(book.page);
    _window.currentState?.restore();
    if (selection != null) _chat.currentState?.quote(selection);
    setState(() {
      _asking = true;
      _quote = selection;
      _chrome = false;
    });
  }

  void _closeAi() => setState(() {
    _asking = false;
    _quote = null;
  });

  Widget _aiWindow() {
    final pdf = _pdf!;
    return FloatingWindow(
      key: _window,
      title: 'Ask AI',
      onClose: _closeAi,
      builder: (context, titleBar) => ChatScreen(
        key: _chat,
        store: widget.store,
        book: book,
        selection: _quote,
        titleBar: titleBar,
        extractPages: () async => [
          for (var i = 0; i < pdf.pageCount; i++) (await pdf.text(i)).text,
        ],
      ),
    );
  }

  Book get book => widget.book;

  static const _focus = FocusMode();

  Future<void> _setFocus(bool on) async {
    setState(() {
      widget.store.setFocusMode(on);
      if (on) {
        _chrome = false;
        _asking = false;
      }
    });
    final quiet = await _focus.set(on);
    if (!mounted || !on) return;
    if (quiet) return _say('Focus mode. Tap the middle to leave.');
    final allow = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Silence notifications too?'),
        content: const Text(
          'Focus mode can turn on Do Not Disturb while you read, and off '
          'again when you leave. Allow Emberleaf on the next screen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (allow == true) await _focus.askAccess();
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (widget.store.focusMode) _focus.set(true);
    _open();
  }

  Future<void> _open() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/page_curl.frag',
      );
      final pdf = await PdfSource.open(widget.store.pdfOf(book));
      if (!mounted) return await pdf.dispose();
      setState(() {
        _shader = program.fragmentShader();
        _pdf = pdf;
        book.pageCount = pdf.pageCount;
        book.page = book.page.clamp(0, pdf.pageCount - 1);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _reading?.cancel();
    if (widget.store.focusMode) _focus.set(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    for (final image in _pages.values) {
      image.dispose();
    }
    for (final image in _marked.values) {
      image.dispose();
    }
    _pdf?.dispose();
    _shader?.dispose();
    _zoom.dispose();
    super.dispose();
  }

  /// Keeps the pages around the current one rendered and drops the rest.
  void _fillCache(bool two) {
    final keep = <int>[
      // Nearest first, so the visible page appears soonest.
      for (var d = 0; d <= (two ? 4 : 2); d++) ...{
        book.page + d,
        book.page - d,
      },
    ].where((i) => i >= 0 && i < book.pageCount).toList();
    final drop = _pages.keys.where((i) => !keep.contains(i)).toList();
    for (final i in drop) {
      _pages.remove(i)!.dispose();
      _marked.remove(i)?.dispose();
    }
    for (final i in keep) {
      if (!_pages.containsKey(i)) _load(i);
    }
  }

  Future<void> _load(int index) async {
    if (!_loading.add(index)) return;
    final target = _target;
    final view = _view;
    final content = _contentOf(index);
    final shown = _shownOf(index);
    final image = await _pdf!
        .render(
          index,
          target.width * shown.width / view.width,
          target.height * shown.height / view.height,
          part: Rect.fromLTRB(
            (shown.left - content.left) / content.width,
            (shown.top - content.top) / content.height,
            (shown.right - content.left) / content.width,
            (shown.bottom - content.top) / content.height,
          ),
        )
        .catchError((Object _) => null);
    _loading.remove(index);
    if (image == null) return;
    if (!mounted || target != _target || view != _view) return image.dispose();
    setState(() {
      _pages.remove(index)?.dispose();
      _pages[index] = image;
      _marked.remove(index)?.dispose();
    });
  }

  /// Every leaf of the book has one shape, taken from its first inside page.
  double get _sheetAspect => _pdf!.aspectOf(book.pageCount > 1 ? 1 : 0);

  /// Where the page's own content lies on its leaf.
  Rect _contentOf(int index) => fitInSheet(_pdf!.aspectOf(index), _sheetAspect);

  static const _whole = Rect.fromLTWH(0, 0, 1, 1);

  /// The part of every leaf on show: all of it, or the section set.
  Rect get _view => book.area ?? _whole;

  /// The part of the view that the page's content reaches.
  Rect _shownOf(int index) {
    final shown = _view.intersect(_contentOf(index));
    // A page of another shape may miss the section altogether.
    return shown.width > 0.01 && shown.height > 0.01
        ? shown
        : _contentOf(index);
  }

  /// The page image with its highlights, so that they curl with the paper,
  /// on white margins if its shape differs from the rest of the book.
  ui.Image? _image(int index) {
    final base = _pages[index];
    if (base == null) return null;
    final existing = _marked[index];
    if (existing != null) return existing;
    final marks = notes
        .highlights(book.id)
        .where((h) => h.page == index)
        .toList();
    final content = _contentOf(index);
    final view = _view;
    final shown = _shownOf(index);
    final wide = shown.width / view.width, tall = shown.height / view.height;
    final odd = wide < 0.99 || tall < 0.99;
    if (marks.isEmpty && !odd) return base;

    final width = (base.width / wide).round();
    final height = (base.height / tall).round();
    final at = Offset(
      (shown.left - view.left) / view.width * width,
      (shown.top - view.top) / view.height * height,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(Colors.white, BlendMode.src)
      ..drawImage(base, at, Paint());
    for (final h in marks) {
      // Multiply keeps the black of the text under the colour.
      final paint = Paint()
        ..color = highlightColors[h.color]
        ..blendMode = BlendMode.multiply;
      for (final r in h.rects) {
        double x(double f) =>
            (content.left + f * content.width - view.left) / view.width * width;
        double y(double f) =>
            (content.top + f * content.height - view.top) /
            view.height *
            height;
        canvas.drawRect(
          Rect.fromLTRB(x(r.left), y(r.top), x(r.right), y(r.bottom)),
          paint,
        );
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return _marked[index] = image;
  }

  void _repaintPage(int index) =>
      setState(() => _marked.remove(index)?.dispose());

  Future<PageText?> _textOf(int page) => _texts[page] ??= _pdf!
      .text(page)
      .then<PageText?>((t) => t)
      .catchError((Object _) => null);

  /// The page under [position] and the point on it as fractions.
  (int, Offset, Rect)? _hit(Offset position) {
    final rects = _turner.currentState?.pageRects() ?? const {};
    for (final e in rects.entries) {
      if (!e.value.contains(position)) continue;
      return (e.key, _onPage(e.key, e.value, position), e.value);
    }
    return null;
  }

  /// A position in the reader as fractions of a page's content.
  Offset _onPage(int page, Rect leaf, Offset position) {
    final c = _contentOf(page);
    final p = position - leaf.topLeft;
    final view = _view;
    return Offset(
      (view.left + p.dx / leaf.width * view.width - c.left) / c.width,
      (view.top + p.dy / leaf.height * view.height - c.top) / c.height,
    );
  }

  Future<void> _longPress(Offset position) async {
    final hit = _hit(position);
    if (hit == null) return;
    final (page, point, _) = hit;
    final press = ++_press;
    final text = await _textOf(page);
    if (!mounted || press != _press) return;
    if (text == null || text.text.trim().isEmpty) {
      return _say('This page has no selectable text. It may be a scan.');
    }
    final index = text.charAt(point);
    if (index == null) return _clearSelection();
    final (start, end) = text.wordAt(index);
    HapticFeedback.selectionClick();
    setState(() {
      _selection = _Selection(page, text, start, end);
      _meaning = null;
      _chrome = false;
    });
  }

  int? _charNear(Offset position) {
    final s = _selection;
    final rect = _turner.currentState?.pageRects()[s?.page];
    if (s == null || rect == null) return null;
    return s.text.charAt(_onPage(s.page, rect, position), slack: 0.08);
  }

  void _longPressDrag(Offset position) {
    final s = _selection;
    final i = _charNear(position);
    if (s == null || i == null) return;
    final (from, to) = s.text.wordAt(i);
    setState(() {
      s.start = math.min(from, s.anchor.$1);
      s.end = math.max(to, s.anchor.$2);
      _meaning = null;
    });
  }

  /// Handles move whole words at a time. A changed selection makes any
  /// meaning on show out of date, so it is dropped and looked up again when
  /// the handle is let go.
  void _moveHandle(bool start, Offset screen) {
    final s = _selection;
    final i = _charNear(_zoom.toScene(screen));
    if (s == null || i == null) return;
    final (from, to) = s.text.wordAt(i);
    final newStart = start
        ? math.min(from, s.text.wordAt(s.end - 1).$1)
        : s.start;
    final newEnd = start ? s.end : math.max(to, s.text.wordAt(s.start).$2);
    if (newStart == s.start && newEnd == s.end) return;
    setState(() {
      s.start = newStart;
      s.end = newEnd;
      _reopenMeaning = _reopenMeaning || _meaning != null;
      _meaning = null;
    });
  }

  void _handleReleased() {
    final s = _selection;
    final reopen = _reopenMeaning;
    _reopenMeaning = false;
    if (s == null || !reopen) return;
    final selected = s.text.textFor(s.start, s.end);
    if (SelectionLayer.isTerm(selected)) _define(selected);
  }

  Future<List<Entry>> _lookUp(String text) =>
      _dictionary.lookup(text, online: widget.store.onlineMeanings);

  void _define(String text) {
    // The card shows a failure; nothing else needs to hear of it.
    final lookup = _lookUp(text)..ignore();
    setState(() {
      _meaning = lookup;
    });
  }

  void _clearSelection() {
    _press++;
    if (_selection == null) return;
    setState(() {
      _selection = null;
      _meaning = null;
    });
  }

  /// A tap closes the selection, or selects the highlight under the finger.
  bool _tapAt(Offset position) {
    if (_selection != null) {
      _clearSelection();
      return true;
    }
    final hit = _hit(position);
    if (hit == null) return false;
    final (page, point, _) = hit;
    final mark = notes
        .highlights(book.id)
        .where((h) => h.page == page && h.rects.any((r) => r.contains(point)))
        .firstOrNull;
    if (mark == null) return false;
    _textOf(page).then((text) {
      if (!mounted || text == null || mark.end > text.text.length) return;
      setState(() {
        _selection = _Selection(page, text, mark.start, mark.end);
        _chrome = false;
      });
    });
    return true;
  }

  Highlight? _highlightAt(_Selection s) => notes
      .highlights(book.id)
      .where((h) => h.page == s.page && h.start < s.end && s.start < h.end)
      .firstOrNull;

  void _highlight(int color) {
    final s = _selection!;
    notes.addHighlight(
      book.id,
      Highlight(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        page: s.page,
        start: s.start,
        end: s.end,
        text: s.text.textFor(s.start, s.end),
        rects: s.text.rectsFor(s.start, s.end),
        color: color,
      ),
    );
    _clearSelection();
    _repaintPage(s.page);
  }

  void _removeHighlight() {
    final s = _selection!;
    final mark = _highlightAt(s);
    if (mark != null) notes.removeHighlight(book.id, mark);
    _clearSelection();
    _repaintPage(s.page);
  }

  Future<void> _saveWord() async {
    final s = _selection!;
    final selected = s.text.textFor(s.start, s.end);
    final context = s.text.contextFor(s.start, s.end);
    final List<Entry> entries;
    try {
      entries = await (_meaning ?? _lookUp(selected));
    } catch (_) {
      // Saving now would keep the word without a meaning for good.
      if (mounted) {
        _say('Not saved: the meaning could not be fetched. Try again online.');
      }
      return;
    }
    final word = Dictionary.normalize(selected);
    if (word.isEmpty) return;
    await notes.saveWord(
      SavedWord(
        word: word,
        meanings: [
          for (final e in entries)
            for (final d in e.definitions.take(3))
              '${e.word == word ? '' : '${e.word}, '}${d.part}: ${d.text}',
          if (entries.any((e) => e.online)) 'From Wiktionary, CC BY-SA',
        ],
        bookId: book.id,
        bookTitle: book.title,
        page: s.page,
        context: context,
      ),
    );
    if (!mounted) return;
    setState(() {});
    _say('"$word" saved to your dictionary.');
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _showNotes() async {
    _clearSelection();
    final page = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) =>
            BookNotesScreen(notes: notes, bookId: book.id, title: book.title),
      ),
    );
    if (!mounted) return;
    for (final image in _marked.values) {
      image.dispose();
    }
    setState(_marked.clear);
    if (page != null) _goTo(page);
  }

  Widget _selectionLayer() {
    final s = _selection!;
    final page = _turner.currentState?.pageRects()[s.page];
    if (page == null) return const SizedBox.shrink();
    final c = _contentOf(s.page);
    Offset onScreen(double x, double y) => MatrixUtils.transformPoint(
      _zoom.value,
      page.topLeft +
          Offset(
            (c.left + x * c.width - _view.left) / _view.width * page.width,
            (c.top + y * c.height - _view.top) / _view.height * page.height,
          ),
    );
    final selected = s.text.textFor(s.start, s.end);
    return SelectionLayer(
      rects: [
        for (final r in s.text.rectsFor(s.start, s.end))
          Rect.fromPoints(onScreen(r.left, r.top), onScreen(r.right, r.bottom)),
      ],
      text: selected,
      meaning: _meaning,
      saved: notes.hasWord(book.id, Dictionary.normalize(selected)),
      highlighted: _highlightAt(s) != null,
      onHandle: _moveHandle,
      onHandleEnd: _handleReleased,
      onDefine: () => _define(selected),
      onSave: _saveWord,
      onHighlight: _highlight,
      onRemoveHighlight: _removeHighlight,
      onClose: _clearSelection,
      onAskAi: () => _askAi(selected),
    );
  }

  void _goTo(int page) {
    _clearSelection();
    setState(() => book.page = page.clamp(0, book.pageCount - 1));
    widget.store.save();
  }

  /// Makes what is zoomed in on the section every page opens at.
  void _setSection(Size screen) {
    final seen = Rect.fromPoints(
      _zoom.toScene(Offset.zero),
      _zoom.toScene(screen.bottomRight(Offset.zero)),
    );
    // In a spread, the page that fills most of the screen.
    Rect? leaf, part;
    var most = 0.0;
    for (final rect in _turner.currentState!.pageRects().values) {
      final common = rect.intersect(seen);
      if (common.width <= 0 || common.height <= 0) continue;
      if (common.width * common.height <= most) continue;
      most = common.width * common.height;
      leaf = rect;
      part = common;
    }
    if (leaf == null || part == null) return;
    final view = _view;
    _showSection(
      Rect.fromLTWH(
        view.left + (part.left - leaf.left) / leaf.width * view.width,
        view.top + (part.top - leaf.top) / leaf.height * view.height,
        part.width / leaf.width * view.width,
        part.height / leaf.height * view.height,
      ),
    );
    _say('Every page now opens here. Tap the middle to change.');
  }

  /// [section] is null to go back to whole pages.
  void _showSection(Rect? section) {
    _clearSelection();
    setState(() {
      book.area = section;
      for (final image in [..._pages.values, ..._marked.values]) {
        image.dispose();
      }
      _pages.clear();
      _marked.clear();
      _loading.clear();
      _zoom.value = Matrix4.identity();
      _zoomed = false;
    });
    widget.store.save();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_asking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeAi(); // back closes the AI window first
      },
      child: _page(),
    );
  }

  Widget _page() {
    return Scaffold(
      backgroundColor: widget.store.paperMode
          ? paperColor
          : const Color(0xFF1E1A17),
      // The keyboard moves the AI window, not the pages.
      resizeToAvoidBottomInset: false,
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'This PDF could not be opened.',
                    style: TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Back'),
                  ),
                ],
              ),
            )
          : _pdf == null
          ? const Center(child: CircularProgressIndicator())
          : _reader(),
    );
  }

  Widget _reader() {
    return LayoutBuilder(
      builder: (context, box) {
        // A set section is read a page at a time.
        final two = box.maxWidth > box.maxHeight && book.area == null;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Rendered above screen resolution so pinch zoom stays readable.
        final target = Size(
          math.min(box.maxWidth / (two ? 2 : 1) * dpr * 1.5, 2200),
          math.min(box.maxHeight * dpr * 1.5, 3000),
        );
        if (target != _target) {
          _selection = null;
          _target = target;
          _loading.clear();
          for (final i in _pages.keys.toList()) {
            _load(i);
          }
        }
        _fillCache(two);
        _timeReading(two);

        return Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _zoom,
                maxScale: 4,
                // One finger turns pages until the reader has pinched in.
                panEnabled: _zoomed,
                onInteractionEnd: (_) {
                  final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
                  if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
                },
                // Unchanged colours unless the paper page is on. The filter
                // stays in the tree so that toggling keeps the turner's state.
                child: ColorFiltered(
                  colorFilter: widget.store.paperMode
                      ? paperFilter
                      : const ColorFilter.mode(
                          Colors.transparent,
                          BlendMode.dst,
                        ),
                  child: PageTurner(
                    key: _turner,
                    pageCount: book.pageCount,
                    pageAspect: _sheetAspect * _view.width / _view.height,
                    image: _image,
                    spread: PageTurner.spreadOfPage(book.page, two),
                    onSpreadChanged: (s) =>
                        _goTo(PageTurner.firstPageOf(s, two)),
                    shader: _shader!,
                    twoPages: two,
                    rightToLeft: book.rightToLeft,
                    onCenterTap: () => setState(() => _chrome = !_chrome),
                    canTurn: !_zoomed,
                    onTurnStart: _clearSelection,
                    onTapAt: _tapAt,
                    onLongPressAt: _longPress,
                    onLongPressDrag: _longPressDrag,
                  ),
                ),
              ),
            ),
            // A ribbon hanging over a bookmarked page.
            if (!_chrome &&
                !widget.store.focusMode &&
                notes.isBookmarked(book.id, book.page))
              const Positioned(
                top: 0,
                right: 12,
                child: IgnorePointer(
                  child: Icon(
                    Icons.bookmark,
                    size: 40,
                    color: Color(0xDDD84B3A),
                  ),
                ),
              ),
            if (_selection != null)
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: _zoom,
                  builder: (_, _) => _selectionLayer(),
                ),
              ),
            if (_chrome) ...[_topBar(), _bottomBar()],
            if (_zoomed || (_chrome && book.area != null))
              Positioned(
                right: 16,
                bottom: 96,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 10,
                  children: [
                    if (_zoomed) ...[
                      FloatingActionButton.small(
                        heroTag: null,
                        tooltip: 'Fit page',
                        onPressed: () => setState(() {
                          _zoom.value = Matrix4.identity();
                          _zoomed = false;
                        }),
                        child: const Icon(Icons.zoom_out_map),
                      ),
                      FloatingActionButton.extended(
                        heroTag: null,
                        onPressed: () => _setSection(box.biggest),
                        icon: const Icon(Icons.push_pin_outlined),
                        label: const Text('Set zoom'),
                      ),
                    ] else
                      FloatingActionButton.extended(
                        heroTag: null,
                        onPressed: () => _showSection(null),
                        icon: const Icon(Icons.zoom_out_map),
                        label: const Text('Full page'),
                      ),
                  ],
                ),
              ),
            if (_asking) _aiWindow(),
          ],
        );
      },
    );
  }

  Widget _topBar() {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: AppBar(
        backgroundColor: const Color(0xE6000000),
        foregroundColor: Colors.white,
        title: Text(book.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Ask AI',
            icon: const Icon(Icons.auto_awesome),
            onPressed: _askAi,
          ),
          IconButton(
            tooltip: notes.isBookmarked(book.id, book.page)
                ? 'Remove bookmark'
                : 'Bookmark this page',
            icon: Icon(
              notes.isBookmarked(book.id, book.page)
                  ? Icons.bookmark
                  : Icons.bookmark_add_outlined,
            ),
            onPressed: () {
              notes.toggleBookmark(book.id, book.page);
              setState(() {});
            },
          ),
          IconButton(
            tooltip: 'Highlights, bookmarks, words',
            icon: const Icon(Icons.format_quote),
            onPressed: _showNotes,
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Reading view',
            icon: const Icon(Icons.chrome_reader_mode_outlined),
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: () => _setFocus(!widget.store.focusMode),
                checked: widget.store.focusMode,
                child: const Text('Focus mode'),
              ),
              CheckedPopupMenuItem(
                value: () => setState(() {
                  widget.store.setPaperMode(!widget.store.paperMode);
                }),
                checked: widget.store.paperMode,
                child: const Text('Paper page'),
              ),
              if (book.area != null)
                PopupMenuItem(
                  value: () => _showSection(null),
                  child: const Text('Clear set zoom'),
                ),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(
                value: () {
                  setState(() => book.rightToLeft = !book.rightToLeft);
                  widget.store.save();
                },
                checked: book.rightToLeft,
                child: const Text('Bound on the right (manga)'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final last = math.max(1, book.pageCount - 1);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Material(
        color: const Color(0xE6000000),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: Directionality(
                  textDirection: book.rightToLeft
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: Slider(
                    value: book.page.toDouble(),
                    max: last.toDouble(),
                    onChanged: book.pageCount > 1
                        ? (v) => _goTo(v.round())
                        : null,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text(
                  '${book.page + 1} / ${book.pageCount}',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
