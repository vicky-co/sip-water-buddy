import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/reader/page_turner.dart';

void main() {
  late List<int> turns;

  // An 800x600 window: one 420 wide page with its spine at x = 190.
  Future<void> pump(WidgetTester tester) async {
    final program = (await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/page_curl.frag'),
    ))!;
    turns = [];
    var spread = 2;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => PageTurner(
            pageCount: 6,
            pageAspect: 0.7,
            image: (_) => null,
            spread: spread,
            shader: program.fragmentShader(),
            onSpreadChanged: (s) => setState(() => turns.add(spread = s)),
          ),
        ),
      ),
    );
  }

  PageTurnerState state(WidgetTester tester) =>
      tester.state<PageTurnerState>(find.byType(PageTurner));

  testWidgets('a swipe from mid-page lifts the edge without a jump', (
    tester,
  ) async {
    await pump(tester);
    final g = await tester.startGesture(const Offset(350, 300));
    await g.moveBy(const Offset(-24, 0));
    await tester.pump();
    // The page edge is at 420 from the spine; it has moved only a little.
    expect(state(tester).corner.dx, closeTo(420 - 48, 1));
    await g.cancel();
    await tester.pumpAndSettle();
  });

  Future<void> slowDrag(WidgetTester tester, double dx) async {
    await tester.timedDrag(
      find.byType(PageTurner),
      Offset(dx, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('forward and back need the same drag', (tester) async {
    await pump(tester);
    await slowDrag(tester, -150);
    await slowDrag(tester, 150);
    expect(turns, [3, 2]);
    await slowDrag(tester, -100);
    await slowDrag(tester, 100);
    expect(turns, [3, 2]);
  });

  testWidgets('a flicked page keeps its speed when let go', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(const Offset(600, 500));
    for (var i = 1; i <= 8; i++) {
      await g.moveBy(
        const Offset(-16, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final released = state(tester).corner.dx;
    await g.up(timeStamp: const Duration(milliseconds: 130));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // The finger moved the corner 32 px per frame.
    expect(released - state(tester).corner.dx, greaterThan(20));
    await tester.pumpAndSettle();
    expect(turns, [3]);
  });
}
