import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A window over the page that can be dragged by its title bar, resized from
/// its corner and shrunk to a bubble. Belongs in a [Stack] that fills the
/// screen. The child keeps its state while shrunk.
class FloatingWindow extends StatefulWidget {
  const FloatingWindow({
    super.key,
    required this.title,
    required this.onClose,
    required this.child,
  });

  final String title;
  final VoidCallback onClose;
  final Widget child;

  @override
  State<FloatingWindow> createState() => FloatingWindowState();
}

class FloatingWindowState extends State<FloatingWindow> {
  static const _margin = 8.0, _minWidth = 260.0, _minHeight = 300.0;

  Size? _size;
  Offset? _at;
  bool _small = false;

  void restore() => setState(() => _small = false);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Positioned.fill(
      child: LayoutBuilder(builder: (context, box) {
        // The window stays above the keyboard and clear of the system bars.
        final top = media.padding.top + _margin;
        final room = Size(
          box.maxWidth - 2 * _margin,
          box.maxHeight -
              top -
              math.max(media.viewInsets.bottom, media.padding.bottom) -
              _margin,
        );
        final wanted = _size ??
            Size(360, math.max(_minHeight, box.maxHeight * 0.6));
        final size = Size(
          wanted.width.clamp(math.min(_minWidth, room.width), room.width),
          wanted.height.clamp(math.min(_minHeight, room.height), room.height),
        );
        Offset inside(Offset p) => Offset(
              p.dx.clamp(_margin, _margin + room.width - size.width),
              p.dy.clamp(top, top + room.height - size.height),
            );
        final at = inside(_at ??
            Offset(box.maxWidth - size.width - _margin,
                box.maxHeight - size.height - _margin));

        return Stack(children: [
          // The window comes first so that it keeps its state when the
          // bubble appears.
          Positioned.fromRect(
            rect: at & size,
            child: Offstage(
              offstage: _small,
              child: Material(
                elevation: 12,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(16),
                child: Stack(children: [
                  Column(children: [
                    _titleBar(at, size, inside),
                    Expanded(child: widget.child),
                  ]),
                  // Dragging the top left corner resizes, holding the
                  // opposite corner still.
                  Positioned(
                    left: 0,
                    top: 0,
                    child: GestureDetector(
                      key: const Key('resize'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => setState(() {
                        final next = Size(
                          (size.width - d.delta.dx)
                              .clamp(_minWidth, at.dx + size.width - _margin),
                          (size.height - d.delta.dy)
                              .clamp(_minHeight, at.dy + size.height - top),
                        );
                        _size = next;
                        _at = at +
                            Offset(size.width - next.width,
                                size.height - next.height);
                      }),
                      child: const Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(Icons.open_in_full, size: 18),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          if (_small)
            Positioned(
              right: 16,
              bottom: 24 + media.padding.bottom,
              child: FloatingActionButton(
                tooltip: 'Open ${widget.title}',
                onPressed: restore,
                child: const Icon(Icons.auto_awesome),
              ),
            ),
        ]);
      }),
    );
  }

  Widget _titleBar(Offset at, Size size, Offset Function(Offset) inside) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (d) => setState(() {
        _size = size;
        _at = inside(at + d.delta);
      }),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Row(children: [
          const SizedBox(width: 44),
          Expanded(
            child: Text(widget.title,
                style: Theme.of(context).textTheme.titleSmall),
          ),
          IconButton(
            tooltip: 'Minimise',
            icon: const Icon(Icons.remove),
            onPressed: () {
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() => _small = true);
            },
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: widget.onClose,
          ),
        ]),
      ),
    );
  }
}
