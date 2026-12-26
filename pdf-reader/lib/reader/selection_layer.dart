import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dictionary/dictionary.dart';
import '../notes/notes.dart';

/// The selection tint, its drag handles and the menu beside it.
///
/// All rectangles are in this widget's own coordinates.
class SelectionLayer extends StatelessWidget {
  const SelectionLayer({
    super.key,
    required this.rects,
    required this.text,
    required this.meaning,
    required this.saved,
    required this.highlighted,
    required this.onHandle,
    required this.onHandleEnd,
    required this.onDefine,
    required this.onSave,
    required this.onHighlight,
    required this.onRemoveHighlight,
    required this.onClose,
    required this.onAskAi,
  });

  final List<Rect> rects;
  final String text;
  final Future<List<Entry>>? meaning;
  final bool saved, highlighted;

  /// A handle was dragged; `true` for the start handle.
  final void Function(bool start, Offset position) onHandle;
  final VoidCallback onHandleEnd;
  final VoidCallback onDefine, onSave, onRemoveHighlight, onClose, onAskAi;
  final ValueChanged<int> onHighlight;

  /// Dictionary actions make sense for a word or a short phrase.
  static bool isTerm(String text) =>
      text.isNotEmpty && text.split(' ').length <= 3;

  @override
  Widget build(BuildContext context) {
    if (rects.isEmpty) return const SizedBox.shrink();
    final bounds = rects.reduce((a, b) => a.expandToInclude(b));
    return LayoutBuilder(
      builder: (context, box) {
        final below = bounds.center.dy < box.maxHeight / 2;
        final room = below
            ? box.maxHeight - bounds.bottom - 44
            : bounds.top - 44;
        final width = math.min(360.0, box.maxWidth - 16);
        final left = (bounds.center.dx - width / 2)
            .clamp(8.0, math.max(8.0, box.maxWidth - width - 8))
            .toDouble();
        return Stack(
          children: [
            for (final r in rects)
              Positioned.fromRect(
                rect: r,
                child: const IgnorePointer(
                  child: ColoredBox(color: Color(0x552F6FED)),
                ),
              ),
            _handle(true, rects.first.bottomLeft),
            _handle(false, rects.last.bottomRight),
            Positioned(
              left: left,
              width: width,
              top: below ? bounds.bottom + 32 : null,
              bottom: below ? null : box.maxHeight - bounds.top + 12,
              child: Center(
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.max(120, math.min(320, room)),
                    ),
                    child: meaning == null ? _menu(context) : _meaning(context),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _handle(bool start, Offset at) {
    return Positioned(
      left: at.dx - 18,
      top: at.dy - 4,
      width: 36,
      height: 36,
      child: _Handle(
        key: ValueKey(start ? 'start-handle' : 'end-handle'),
        anchor: at,
        onMove: (p) => onHandle(start, p),
        onEnd: onHandleEnd,
      ),
    );
  }

  Widget _menu(BuildContext context) {
    Widget action(IconData icon, String label, VoidCallback? onTap) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (isTerm(text)) action(Icons.search, 'Meaning', onDefine),
              if (isTerm(text))
                action(
                  saved ? Icons.check : Icons.library_add_outlined,
                  saved ? 'Saved' : 'Save word',
                  saved ? null : onSave,
                ),
              action(Icons.auto_awesome, 'Ask AI', onAskAi),
              action(Icons.copy, 'Copy', () {
                Clipboard.setData(ClipboardData(text: text));
                onClose();
              }),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < highlightColors.length; i++)
                IconButton(
                  tooltip:
                      'Highlight ${const ['yellow', 'green', 'blue', 'pink'][i]}',
                  onPressed: () => onHighlight(i),
                  icon: Icon(Icons.circle, color: highlightColors[i], size: 28),
                ),
              if (highlighted)
                IconButton(
                  tooltip: 'Remove highlight',
                  onPressed: onRemoveHighlight,
                  icon: const Icon(Icons.format_color_reset),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _meaning(BuildContext context) {
    return FutureBuilder<List<Entry>>(
      future: meaning,
      builder: (context, snapshot) {
        final entries = snapshot.data;
        if (entries == null && !snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(),
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                children: [
                  if (snapshot.hasError)
                    Text(
                      '"$text" isn\'t in the built-in dictionary, and the '
                      'online one couldn\'t be reached. Check your '
                      'connection.',
                    )
                  else if (entries == null || entries.isEmpty)
                    Text('No meaning found for "$text".'),
                  for (final e in entries ?? const <Entry>[]) ...[
                    Text(
                      e.word,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final d in e.definitions)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${d.part}  ',
                                style: const TextStyle(
                                  fontStyle: FontStyle.italic,
                                  color: Color(0xFF9A6738),
                                ),
                              ),
                              TextSpan(text: d.text),
                            ],
                          ),
                        ),
                      ),
                  ],
                  if (entries != null && entries.any((e) => e.online))
                    Text(
                      'From Wiktionary, CC BY-SA',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: saved ? null : onSave,
                  child: Text(saved ? 'Saved' : 'Save to dictionary'),
                ),
                TextButton(onPressed: onClose, child: const Text('Close')),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Handle extends StatefulWidget {
  const _Handle({
    super.key,
    required this.anchor,
    required this.onMove,
    required this.onEnd,
  });

  final Offset anchor;
  final ValueChanged<Offset> onMove;
  final VoidCallback onEnd;

  @override
  State<_Handle> createState() => _HandleState();
}

class _HandleState extends State<_Handle> {
  Offset _anchor = Offset.zero, _down = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanDown: (d) {
        _anchor = widget.anchor;
        _down = d.globalPosition;
      },
      onPanEnd: (_) => widget.onEnd(),
      onPanCancel: widget.onEnd,
      // Aim at the line of text just above the handle, not under the finger.
      onPanUpdate: (d) => widget.onMove(
        _anchor + (d.globalPosition - _down) - const Offset(0, 6),
      ),
      child: const Align(
        alignment: Alignment.topCenter,
        child: Icon(Icons.circle, size: 16, color: Color(0xFF2F6FED)),
      ),
    );
  }
}
