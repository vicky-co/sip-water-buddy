import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import '../library/pdf_source.dart';
import 'page_turner.dart';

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

  Book get book => widget.book;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _open();
  }

  Future<void> _open() async {
    try {
      final program =
          await ui.FragmentProgram.fromAsset('shaders/page_curl.frag');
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
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    for (final image in _pages.values) {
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
      for (var d = 0; d <= (two ? 4 : 2); d++) ...{book.page + d, book.page - d}
    ].where((i) => i >= 0 && i < book.pageCount).toList();
    final drop = _pages.keys.where((i) => !keep.contains(i)).toList();
    for (final i in drop) {
      _pages.remove(i)!.dispose();
    }
    for (final i in keep) {
      if (!_pages.containsKey(i)) _load(i);
    }
  }

  Future<void> _load(int index) async {
    if (!_loading.add(index)) return;
    final target = _target;
    final image =
        await _pdf!.render(index, target.width, target.height).catchError(
              (Object _) => null,
            );
    _loading.remove(index);
    if (image == null) return;
    if (!mounted || target != _target) return image.dispose();
    setState(() {
      _pages.remove(index)?.dispose();
      _pages[index] = image;
    });
  }

  void _goTo(int page) {
    setState(() => book.page = page.clamp(0, book.pageCount - 1));
    widget.store.save();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1E1A17),
      body: _error != null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('This PDF could not be opened.',
                    style: TextStyle(color: Colors.white)),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Back')),
              ]),
            )
          : _pdf == null
              ? const Center(child: CircularProgressIndicator())
              : _reader(),
    );
  }

  Widget _reader() {
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth > box.maxHeight;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      // Rendered above screen resolution so pinch zoom stays readable.
      final target = Size(
        math.min(box.maxWidth / (two ? 2 : 1) * dpr * 1.5, 2200),
        math.min(box.maxHeight * dpr * 1.5, 3000),
      );
      if (target != _target) {
        _target = target;
        _loading.clear();
        for (final i in _pages.keys.toList()) {
          _load(i);
        }
      }
      _fillCache(two);

      return Stack(children: [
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
            child: IgnorePointer(
              ignoring: _zoomed,
              child: PageTurner(
                key: _turner,
                pageCount: book.pageCount,
                pageAspect: _pdf!.aspectOf(book.page),
                image: (i) => _pages[i],
                spread: PageTurner.spreadOfPage(book.page, two),
                onSpreadChanged: (s) => _goTo(PageTurner.firstPageOf(s, two)),
                shader: _shader!,
                twoPages: two,
                rightToLeft: book.rightToLeft,
                onCenterTap: () => setState(() => _chrome = !_chrome),
              ),
            ),
          ),
        ),
        if (_zoomed)
          Positioned(
            right: 16,
            bottom: 96,
            child: FloatingActionButton.small(
              tooltip: 'Fit page',
              onPressed: () => setState(() {
                _zoom.value = Matrix4.identity();
                _zoomed = false;
              }),
              child: const Icon(Icons.zoom_out_map),
            ),
          ),
        if (_chrome) ...[_topBar(), _bottomBar()],
      ]);
    });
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
            tooltip: book.rightToLeft
                ? 'Bound on the right (manga)'
                : 'Bound on the left',
            icon: Icon(book.rightToLeft
                ? Icons.format_textdirection_r_to_l
                : Icons.format_textdirection_l_to_r),
            onPressed: () {
              setState(() => book.rightToLeft = !book.rightToLeft);
              widget.store.save();
            },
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
          child: Row(children: [
            Expanded(
              child: Directionality(
                textDirection:
                    book.rightToLeft ? TextDirection.rtl : TextDirection.ltr,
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
              child: Text('${book.page + 1} / ${book.pageCount}',
                  style: const TextStyle(color: Colors.white)),
            ),
          ]),
        ),
      ),
    );
  }
}
