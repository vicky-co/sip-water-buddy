// The wooden parts of the library.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const bookcaseRowHeight = 204.0;
const bookcaseSide = 14.0; // width of each upright
const shelfFront = 30.0; // height of a shelf's front edge
const _shelfDepth = 14.0; // how much of a shelf's top can be seen

/// The two textures, painted by tool/build_wood.py.
class Wood {
  const Wood(this.panel, this.board);

  final ui.Image panel, board;

  static Future<Wood>? _loading;

  static Future<Wood> load() => _loading ??= () async {
    Future<ui.Image> image(String name) async {
      final bytes = await rootBundle.load('assets/wood/$name.jpg');
      return decodeImageFromList(bytes.buffer.asUint8List());
    }

    return Wood(await image('panel'), await image('board'));
  }();
}

/// Covers [area] with [texture] at half size, laid from [origin].
void _wood(
  Canvas canvas,
  Rect area,
  ui.Image? texture, {
  Offset origin = Offset.zero,
  bool upright = false,
}) {
  final paint = Paint()..color = const Color(0xFF4A2A18);
  if (texture != null) {
    final place = Matrix4.translationValues(origin.dx, origin.dy, 0);
    if (upright) place.rotateZ(math.pi / 2);
    place.scaleByDouble(0.5, 0.5, 1, 1);
    paint
      ..color = Colors.black
      ..filterQuality = FilterQuality.medium
      ..shader = ImageShader(
        texture,
        TileMode.repeated,
        TileMode.repeated,
        place.storage,
      );
  }
  canvas.drawRect(area, paint);
}

/// Darkness fading away from one edge of [area].
void _shade(Canvas canvas, Rect area, Alignment from, double strength) {
  canvas.drawRect(
    area,
    Paint()
      ..shader = LinearGradient(
        begin: from,
        end: -from,
        colors: [
          Colors.black.withValues(alpha: strength),
          Colors.transparent,
        ],
      ).createShader(area),
  );
}

/// One compartment of the case: its back, its shelf and the two uprights.
class CompartmentPainter extends CustomPainter {
  const CompartmentPainter(this.row, this.wood);

  final int row; // so that no two boards have the same grain
  final Wood? wood; // flat colour until it has loaded

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final front = h - shelfFront, back = front - _shelfDepth;

    // The back of the case. Its planks run on from one compartment to the
    // next.
    final panel = Rect.fromLTRB(0, 0, w, front);
    _wood(canvas, panel, wood?.panel, origin: Offset(0, -row * h));
    canvas.drawRect(panel, Paint()..color = const Color(0x40000000));
    _shade(canvas, Rect.fromLTWH(0, 0, w, 46), Alignment.topCenter, 0.38);
    _shade(
      canvas,
      Rect.fromLTWH(bookcaseSide, 0, 22, back),
      Alignment.centerLeft,
      0.22,
    );
    _shade(
      canvas,
      Rect.fromLTWH(w - bookcaseSide - 22, 0, 22, back),
      Alignment.centerRight,
      0.22,
    );

    // The top of the shelf, narrowing towards the back.
    final top = Path()
      ..moveTo(bookcaseSide + 8, back)
      ..lineTo(w - bookcaseSide - 8, back)
      ..lineTo(w - bookcaseSide, front)
      ..lineTo(bookcaseSide, front)
      ..close();
    canvas.save();
    canvas.clipPath(top);
    final surface = Rect.fromLTRB(0, back, w, front);
    _wood(canvas, surface, wood?.board, origin: Offset(row * 137, back));
    canvas.drawRect(surface, Paint()..color = const Color(0x1FFFE0B8));
    _shade(canvas, surface, Alignment.topCenter, 0.28);
    canvas.restore();

    // Its front edge, catching the light along the top.
    final edge = Rect.fromLTRB(0, front, w, h);
    _wood(canvas, edge, wood?.board, origin: Offset(row * -211, front - 22));
    _shade(canvas, edge, Alignment.bottomCenter, 0.2);
    canvas.drawRect(
      Rect.fromLTWH(0, front, w, 1.5),
      Paint()..color = const Color(0x4DF2CFA6),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h - 1.5, w, 1.5),
      Paint()..color = const Color(0x66000000),
    );

    for (final x in [0.0, w - bookcaseSide]) {
      final side = Rect.fromLTWH(x, 0, bookcaseSide, h);
      _wood(
        canvas,
        side,
        wood?.board,
        origin: Offset(x + 40, -row * h),
        upright: true,
      );
      _shade(
        canvas,
        side,
        x == 0 ? Alignment.centerLeft : Alignment.centerRight,
        0.18,
      );
      canvas.drawRect(
        Rect.fromLTWH(x == 0 ? bookcaseSide - 1 : x, 0, 1, h),
        Paint()..color = const Color(0x33F2CFA6),
      );
    }
  }

  @override
  bool shouldRepaint(CompartmentPainter old) =>
      old.row != row || old.wood != wood;
}
