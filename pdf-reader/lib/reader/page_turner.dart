import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'curl_geometry.dart';

/// Page images by index. Returns null while a page is still rendering.
typedef PageImage = ui.Image? Function(int index);

/// Shows a book and turns its pages under the finger.
///
/// [spread] is the index of the current view: a page in single mode, or a pair
/// of facing pages (cover alone on the right) in two-page mode.
class PageTurner extends StatefulWidget {
  const PageTurner({
    super.key,
    required this.pageCount,
    required this.pageAspect,
    required this.image,
    required this.spread,
    required this.onSpreadChanged,
    required this.shader,
    this.twoPages = false,
    this.rightToLeft = false,
    this.onCenterTap,
    this.canTurn = true,
    this.onTurnStart,
    this.onTapAt,
    this.onLongPressAt,
    this.onLongPressDrag,
  });

  final int pageCount;
  final double pageAspect; // width / height
  final PageImage image;
  final int spread;
  final ValueChanged<int> onSpreadChanged;
  final ui.FragmentShader shader;
  final bool twoPages;
  final bool rightToLeft;
  final VoidCallback? onCenterTap;

  /// False while zoomed in, when dragging pans the page instead.
  final bool canTurn;
  final VoidCallback? onTurnStart;

  /// Returns true if the tap was used, so it neither turns nor toggles.
  final bool Function(Offset position)? onTapAt;
  final ValueChanged<Offset>? onLongPressAt, onLongPressDrag;

  static int spreadCount(int pages, bool two) => two ? pages ~/ 2 + 1 : pages;
  static int spreadOfPage(int page, bool two) => two ? (page + 1) ~/ 2 : page;
  static int firstPageOf(int spread, bool two) =>
      two ? math.max(0, spread * 2 - 1) : spread;

  @override
  State<PageTurner> createState() => PageTurnerState();
}

class PageTurnerState extends State<PageTurner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this)
    ..addListener(_onTick);

  /// +1 turning forward, -1 bringing the previous page back, 0 at rest.
  int _direction = 0;
  double _cornerY = 0;
  Offset _corner = Offset.zero; // where the dragged corner currently is
  Offset _grab = Offset.zero; // where the finger first touched
  Curve _curve = Curves.easeInOutSine;
  bool _arc = true; // whether the settle lifts the corner off the edge

  @visibleForTesting
  Offset get corner => _corner;
  Offset _from = Offset.zero, _to = Offset.zero;
  bool _commit = false;
  bool _cancelled = false; // the system took the touch away mid-drag

  Size _page = Size.zero;
  Offset _spine = Offset.zero;
  ui.Image? _blank;

  int get _count => PageTurner.spreadCount(widget.pageCount, widget.twoPages);
  bool get turning => _direction != 0;

  @override
  void initState() {
    super.initState();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFFF7F4EC), BlendMode.src);
    _blank = recorder.endRecording().toImageSync(2, 2);
  }

  @override
  void dispose() {
    _anim.dispose();
    _blank?.dispose();
    super.dispose();
  }

  void _layout(Size box) {
    final leaves = widget.twoPages ? 2 : 1;
    final a = widget.pageAspect;
    final h = math.min(box.height, box.width / (a * leaves));
    _page = Size(h * a, h);
    final bookWidth = _page.width * leaves;
    var x = (box.width - bookWidth) / 2 + (widget.twoPages ? _page.width : 0);
    if (widget.rightToLeft) x = box.width - x;
    _spine = Offset(x, (box.height - h) / 2);
  }

  /// Where each visible page lies, by page index.
  Map<int, Rect> pageRects() {
    if (_page.isEmpty) return const {};
    final onSpineSide = widget.rightToLeft
        ? (_spine - Offset(_page.width, 0)) & _page
        : _spine & _page;
    final otherSide = widget.rightToLeft
        ? _spine & _page
        : (_spine - Offset(_page.width, 0)) & _page;
    final first = widget.twoPages ? widget.spread * 2 : widget.spread;
    return {
      if (first < widget.pageCount) first: onSpineSide,
      if (widget.twoPages && first > 0) first - 1: otherSide,
    };
  }

  /// Canvas position to page coordinates (always as if bound on the left).
  Offset _toPage(Offset p) {
    final q = p - _spine;
    return widget.rightToLeft ? Offset(-q.dx, q.dy) : q;
  }

  bool _canTurn(int direction) {
    final next = widget.spread + direction;
    return next >= 0 && next < _count;
  }

  Offset get _rest => Offset(_page.width, _cornerY);
  Offset get _turned => Offset(-_page.width, _cornerY);

  /// The corner starts at the page edge and moves with the finger's travel,
  /// so nothing jumps however far from the edge the swipe began.
  Offset _cornerFor(Offset finger) {
    final travel = finger - _grab;
    // In single-page view the left page is off screen, so the corner covers
    // two page widths while the finger covers one.
    final gain = widget.twoPages ? 1.0 : 2.0;
    final from = _direction > 0 ? _rest : _turned;
    return Offset(
      (from.dx + travel.dx * gain).clamp(-_page.width, _page.width).toDouble(),
      from.dy + travel.dy,
    );
  }

  void _dragStart(DragStartDetails d) {
    widget.onTurnStart?.call();
    if (_anim.isAnimating) _finish();
    _direction = 0;
    _grab = _toPage(d.localPosition);
    _cornerY = _grab.dy < _page.height / 2 ? 0 : _page.height;
  }

  void _dragUpdate(DragUpdateDetails d) {
    final finger = _toPage(d.localPosition);
    if (_direction == 0) {
      final dx = widget.rightToLeft ? -d.delta.dx : d.delta.dx;
      if (dx == 0) return;
      final direction = dx < 0 ? 1 : -1;
      if (!_canTurn(direction)) return;
      _direction = direction;
    }
    setState(() => _corner = _cornerFor(finger));
  }

  void _dragEnd(DragEndDetails d) {
    if (_direction == 0) return;
    if (_cancelled) {
      _commit = false;
      _settle(_direction > 0 ? _rest : _turned);
      return;
    }
    var v = d.velocity.pixelsPerSecond.dx;
    if (widget.rightToLeft) v = -v;
    final flicked = v.abs() > 350;
    final forward = _direction > 0;
    final start = forward ? _rest : _turned;
    final progress = (_corner.dx - start.dx).abs() / (_page.width * 2);
    _commit = flicked ? (forward ? v < 0 : v > 0) : progress > 0.3;
    final to = forward == _commit ? _turned : _rest;

    // Ease out, starting at the speed the finger left the page with: a cubic
    // ease-out begins three times faster than its average.
    final distance = (to - _corner).distance;
    final speed = v.abs() * (widget.twoPages ? 1 : 2);
    final natural = 180 + 320 * distance / (_page.width * 2);
    final matched = speed > 0 ? 3000 * distance / speed : natural;
    _settle(
      to,
      curve: Curves.easeOutCubic,
      milliseconds: math.max(140, math.min(natural, matched)).round(),
      arc: false,
    );
  }

  /// Turns one page with the full animation (tap or button).
  void turn(int direction) {
    if (_anim.isAnimating) _finish();
    if (!_canTurn(direction) || _page.isEmpty) return;
    widget.onTurnStart?.call();
    _direction = direction;
    _cornerY = _page.height;
    _corner = direction > 0 ? _rest : _turned;
    _commit = true;
    _settle(direction > 0 ? _turned : _rest);
  }

  void _settle(
    Offset to, {
    Curve curve = Curves.easeInOutSine,
    int? milliseconds,
    bool arc = true,
  }) {
    _from = _corner;
    _to = to;
    _curve = curve;
    _arc = arc;
    final travel = (to - _from).distance / (_page.width * 2);
    _anim.duration = Duration(
      milliseconds: milliseconds ?? (160 + 420 * travel).round(),
    );
    _anim.forward(from: 0).whenComplete(_finish);
  }

  void _onTick() {
    final t = _curve.transform(_anim.value);
    // On a tap the corner rises off the edge on the way across, like a lifted
    // page. A released drag carries straight on from where the finger left it.
    final lift = _arc
        ? math.sin(math.pi * t) *
              _page.height *
              0.12 *
              ((_to.dx - _from.dx).abs() / (_page.width * 2))
        : 0.0;
    setState(() {
      _corner =
          Offset.lerp(_from, _to, t)! + Offset(0, _cornerY == 0 ? lift : -lift);
    });
  }

  void _finish() {
    if (_direction == 0) return;
    _anim.stop();
    final next = widget.spread + (_commit ? _direction : 0);
    setState(() => _direction = 0);
    _commit = false;
    if (next != widget.spread) widget.onSpreadChanged(next);
  }

  void _tap(TapUpDetails d) {
    if (widget.onTapAt?.call(d.localPosition) ?? false) return;
    final box = context.size!;
    var x = d.localPosition.dx / box.width;
    if (widget.rightToLeft) x = 1 - x;
    if (x > 0.7 && widget.canTurn) {
      turn(1);
    } else if (x < 0.3 && widget.canTurn) {
      turn(-1);
    } else {
      widget.onCenterTap?.call();
    }
  }

  ui.Image _img(int page) {
    if (page < 0 || page >= widget.pageCount) return _blank!;
    return widget.image(page) ?? _blank!;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _layout(constraints.biggest);
        final two = widget.twoPages;
        // The leaf that moves lies between spread `base` and `base + 1`.
        final base = _direction < 0 ? widget.spread - 1 : widget.spread;
        final right = two ? base * 2 : base;
        final ui.Image front, back, under, left;
        if (two) {
          front = _img(right);
          back = turning ? _img(right + 1) : _blank!;
          under = turning ? _img(right + 2) : _blank!;
          left = _img(right - 1);
        } else {
          front = _img(base);
          under = turning ? _img(base + 1) : _blank!;
          back = left = _blank!;
        }
        final curl = turning
            ? CurlGeometry.drag(_page, _cornerY, _corner)
            : CurlGeometry.flat(_page);
        final turnDrag = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _tap,
          onLongPressStart: widget.onLongPressAt == null
              ? null
              : (d) => widget.onLongPressAt!(d.localPosition),
          onLongPressMoveUpdate: widget.onLongPressDrag == null
              ? null
              : (d) => widget.onLongPressDrag!(d.localPosition),
          child: CustomPaint(
            size: constraints.biggest,
            painter: _CurlPainter(
              shader: widget.shader,
              spine: _spine,
              page: _page,
              curl: curl,
              images: [front, back, under, left],
              twoPages: two,
              rightToLeft: widget.rightToLeft,
              // Nothing on the right of the last spread of an odd-length book.
              hideRight: two && !turning && right >= widget.pageCount,
              hideLeft: two && right == 0,
              turning: turning,
            ),
          ),
        );
        return Listener(
          onPointerDown: (_) => _cancelled = false,
          onPointerCancel: (_) => _cancelled = true,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              if (widget.canTurn)
                _TurnRecognizer:
                    GestureRecognizerFactoryWithHandlers<_TurnRecognizer>(
                      _TurnRecognizer.new,
                      (r) => r
                        ..dragStartBehavior = DragStartBehavior.down
                        ..onStart = _dragStart
                        ..onUpdate = _dragUpdate
                        ..onEnd = _dragEnd,
                    ),
            },
            child: turnDrag,
          ),
        );
      },
    );
  }
}

/// A one-finger drag. A second finger landing before the drag has begun means
/// a pinch, so it steps aside and lets the zoom have both.
class _TurnRecognizer extends HorizontalDragGestureRecognizer {
  int? _finger;
  bool _turning = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_finger == null) {
      _finger = event.pointer;
      super.addAllowedPointer(event);
    } else if (!_turning) {
      resolve(GestureDisposition.rejected);
    }
  }

  @override
  void acceptGesture(int pointer) {
    _turning = true;
    super.acceptGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    _finger = null;
    _turning = false;
  }
}

class _CurlPainter extends CustomPainter {
  _CurlPainter({
    required this.shader,
    required this.spine,
    required this.page,
    required this.curl,
    required this.images,
    required this.twoPages,
    required this.rightToLeft,
    required this.hideRight,
    required this.hideLeft,
    required this.turning,
  });

  final ui.FragmentShader shader;
  final Offset spine;
  final Size page;
  final CurlGeometry curl;
  final List<ui.Image> images;
  final bool twoPages, rightToLeft, hideRight, hideLeft, turning;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [
      spine.dx, spine.dy, page.width, page.height, //
      curl.fold.dx, curl.fold.dy, curl.normal.dx, curl.normal.dy,
      curl.radius, twoPages ? 1.0 : 0.0, rightToLeft ? 1.0 : 0.0,
    ];
    for (var i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    for (var i = 0; i < images.length; i++) {
      shader.setImageSampler(i, images[i]);
    }

    // The closed cover and the last page have nothing on one side.
    final leftSide = (hideLeft && !rightToLeft) || (hideRight && rightToLeft);
    final rightSide = (hideRight && !rightToLeft) || (hideLeft && rightToLeft);
    var clip = Offset.zero & size;
    if (!turning && leftSide) {
      clip = Rect.fromLTRB(spine.dx, 0, size.width, size.height);
    } else if (!turning && rightSide) {
      clip = Rect.fromLTRB(0, 0, spine.dx, size.height);
    }
    canvas.save();
    canvas.clipRect(clip);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CurlPainter old) => true;
}
