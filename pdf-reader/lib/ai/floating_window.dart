import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Builds the window's title bar, which drags it, around [title] and [actions].
typedef TitleBar = Widget Function(Widget title, List<Widget> actions);

/// A window over the page that can be dragged by its title bar, resized from
/// its corner and shrunk to a bubble. Belongs in a [Stack] that fills the
/// screen. The child keeps its state while shrunk.
class FloatingWindow extends StatefulWidget {
  const FloatingWindow({
    super.key,
    required this.title,
    required this.onClose,
    required this.builder,
  });

  final String title;
  final VoidCallback onClose;
  final Widget Function(BuildContext context, TitleBar titleBar) builder;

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
      child: LayoutBuilder(
        builder: (context, box) {
          // The window stays above the keyboard and clear of the system bars.
          final top = media.padding.top + _margin;
          final room = Size(
            box.maxWidth - 2 * _margin,
            box.maxHeight -
                top -
                math.max(media.viewInsets.bottom, media.padding.bottom) -
                _margin,
          );
          final wanted =
              _size ?? Size(360, math.max(_minHeight, box.maxHeight * 0.55));
          final size = Size(
            wanted.width.clamp(math.min(_minWidth, room.width), room.width),
            wanted.height.clamp(math.min(_minHeight, room.height), room.height),
          );
          Offset inside(Offset p) => Offset(
            p.dx.clamp(_margin, _margin + room.width - size.width),
            p.dy.clamp(top, top + room.height - size.height),
          );
          final at = inside(
            _at ??
                Offset(
                  box.maxWidth - size.width - _margin,
                  box.maxHeight - size.height - _margin,
                ),
          );

          return Stack(
            children: [
              // The window comes first so that it keeps its state when the
              // bubble appears.
              Positioned.fromRect(
                rect: at & size,
                child: Offstage(
                  offstage: _small,
                  child: Material(
                    elevation: 3,
                    shadowColor: const Color(0x40000000),
                    // A hint of the page shows through.
                    color: Theme.of(context).colorScheme.surface
                        .withAlpha(0xF5),
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                      side: const BorderSide(color: Color(0x0F000000)),
                    ),
                    child: Stack(
                      children: [
                        widget.builder(
                          context,
                          (title, actions) =>
                              _titleBar(at, size, inside, title, actions),
                        ),
                        // Dragging the top left corner resizes, holding the
                        // opposite corner still.
                        // A grab mark, to show that the window moves.
                        const Positioned(
                          top: 6,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Center(
                              child: SizedBox(
                                width: 28,
                                height: 3,
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: Color(0x26000000),
                                    shape: StadiumBorder(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 0,
                          child: GestureDetector(
                            key: const Key('resize'),
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (d) => setState(() {
                              final next = Size(
                                (size.width - d.delta.dx).clamp(
                                  _minWidth,
                                  at.dx + size.width - _margin,
                                ),
                                (size.height - d.delta.dy).clamp(
                                  _minHeight,
                                  at.dy + size.height - top,
                                ),
                              );
                              _size = next;
                              _at =
                                  at +
                                  Offset(
                                    size.width - next.width,
                                    size.height - next.height,
                                  );
                            }),
                            child: const SizedBox.square(dimension: 28),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_small)
                Positioned(
                  right: 16,
                  bottom: 24 + media.padding.bottom,
                  child: FloatingActionButton.small(
                    elevation: 2,
                    tooltip: 'Open ${widget.title}',
                    onPressed: restore,
                    child: const Icon(Icons.auto_awesome),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _titleBar(
    Offset at,
    Size size,
    Offset Function(Offset) inside,
    Widget title,
    List<Widget> actions,
  ) {
    Widget button(String tooltip, IconData icon, VoidCallback onPressed) =>
        IconButton(
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: const Color(0x8A000000),
          icon: Icon(icon),
          onPressed: onPressed,
        );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (d) => setState(() {
        _size = size;
        _at = inside(at + d.delta);
      }),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
        child: Row(
          children: [
            Expanded(child: title),
            ...actions,
            button('Minimise', Icons.remove, () {
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() => _small = true);
            }),
            button('Close', Icons.close, widget.onClose),
          ],
        ),
      ),
    );
  }
}
