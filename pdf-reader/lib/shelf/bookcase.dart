// The wooden parts of the library, painted so that no image files are needed.
import 'dart:math' as math;

import 'package:flutter/material.dart';

const bookcaseRowHeight = 204.0;
const bookcaseSide = 14.0; // width of each upright
const shelfFront = 30.0; // height of a shelf's front edge
const _shelfDepth = 14.0; // how much of a shelf's top can be seen

/// A board of light oak: a base tone with grain running along it.
void _wood(
  Canvas canvas,
  Rect area,
  int seed, {
  Color tone = const Color(0xFFC99F72),
  bool upright = false,
}) {
  canvas.save();
  canvas.clipRect(area);
  canvas.drawRect(area, Paint()..color = tone);
  if (upright) {
    canvas.translate(area.right, area.top);
    canvas.rotate(math.pi / 2);
    area = Rect.fromLTWH(0, 0, area.height, area.width);
  }
  final random = math.Random(seed);
  final lines = (area.height / 2.5).ceil();
  for (var i = 0; i < lines; i++) {
    final y = area.top + random.nextDouble() * area.height;
    final path = Path()..moveTo(area.left, y);
    for (var x = area.left; x < area.right; x += 90) {
      path.quadraticBezierTo(
        x + 45,
        y + random.nextDouble() * 5 - 2.5,
        x + 90,
        y + random.nextDouble() * 2 - 1,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5 + random.nextDouble() * 1.3
        ..color =
            (random.nextInt(4) == 0
                    ? const Color(0xFFF3D9B5)
                    : const Color(0xFF6E4524))
                .withValues(alpha: 0.08 + random.nextDouble() * 0.14),
    );
  }
  canvas.restore();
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
  const CompartmentPainter(this.row);

  final int row; // so that no two boards have the same grain

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final front = h - shelfFront, back = front - _shelfDepth;

    // The back of the case, in shadow under the shelf above.
    final panel = Rect.fromLTRB(0, 0, w, front);
    _wood(canvas, panel, row * 4, tone: const Color(0xFFA87C54));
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
    _wood(canvas, surface, row * 4 + 1, tone: const Color(0xFFD9B488));
    _shade(canvas, surface, Alignment.topCenter, 0.28);
    canvas.restore();

    // Its front edge, catching the light along the top.
    final edge = Rect.fromLTRB(0, front, w, h);
    _wood(canvas, edge, row * 4 + 2);
    _shade(canvas, edge, Alignment.bottomCenter, 0.2);
    canvas.drawRect(
      Rect.fromLTWH(0, front, w, 1.5),
      Paint()..color = const Color(0x99FFF0D8),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h - 1.5, w, 1.5),
      Paint()..color = const Color(0x66000000),
    );

    for (final x in [0.0, w - bookcaseSide]) {
      final side = Rect.fromLTWH(x, 0, bookcaseSide, h);
      _wood(canvas, side, row * 4 + 3, upright: true);
      _shade(
        canvas,
        side,
        x == 0 ? Alignment.centerLeft : Alignment.centerRight,
        0.18,
      );
      canvas.drawRect(
        Rect.fromLTWH(x == 0 ? bookcaseSide - 1 : x, 0, 1, h),
        Paint()..color = const Color(0x66FFF0D8),
      );
    }
  }

  @override
  bool shouldRepaint(CompartmentPainter old) => old.row != row;
}
