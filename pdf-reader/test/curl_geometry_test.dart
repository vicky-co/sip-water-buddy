import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/reader/curl_geometry.dart';
import 'package:pagely/reader/page_turner.dart';

void main() {
  const page = Size(300, 500);

  test('the dragged corner follows the finger', () {
    for (final cornerY in [0.0, 500.0]) {
      for (final target in [const Offset(250, 450), const Offset(40, 300)]) {
        final t = CurlGeometry.constrain(page, cornerY, target);
        final at = CurlGeometry.drag(
          page,
          cornerY,
          target,
        ).project(Offset(300, cornerY));
        expect((at - t).distance, lessThan(0.001));
      }
    }
  });

  test('the spine never lifts, however far the finger goes', () {
    final random = math.Random(1);
    for (var i = 0; i < 2000; i++) {
      final target = Offset(
        random.nextDouble() * 1200 - 600,
        random.nextDouble() * 1500 - 500,
      );
      final curl = CurlGeometry.drag(page, i.isEven ? 0 : page.height, target);
      for (final spine in [Offset.zero, const Offset(0, 500)]) {
        expect(
          (curl.project(spine) - spine).distance,
          lessThan(1),
          reason: '$target',
        );
      }
    }
  });

  test('a finished turn leaves nothing over the page below', () {
    final curl = CurlGeometry.drag(page, 500, const Offset(-300, 500));
    for (var x = 0.0; x <= 300; x += 10) {
      expect(curl.project(Offset(x, 250)).dx, lessThanOrEqualTo(0.001));
    }
  });

  test('pages pair up as cover, then facing pages', () {
    expect(
      [for (var p = 0; p < 6; p++) PageTurner.spreadOfPage(p, true)],
      [0, 1, 1, 2, 2, 3],
    );
    expect(PageTurner.spreadCount(6, true), 4);
    expect(PageTurner.spreadCount(5, true), 3);
    expect(PageTurner.firstPageOf(2, true), 3);
  });
}
