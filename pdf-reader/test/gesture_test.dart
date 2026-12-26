import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/reader/page_turner.dart';

/// The turner inside a zoomable viewer, as the reader uses it.
void main() {
  late List<int> turns;
  late TransformationController zoom;

  Future<void> pump(WidgetTester tester) async {
    final program = (await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/page_curl.frag'),
    ))!;
    turns = [];
    zoom = TransformationController();
    var spread = 2;
    await tester.pumpWidget(
      MaterialApp(
        home: InteractiveViewer(
          transformationController: zoom,
          panEnabled: false,
          maxScale: 4,
          child: StatefulBuilder(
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
      ),
    );
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset by) async {
    final g = await tester.startGesture(from);
    for (var i = 0; i < 20; i++) {
      await g.moveBy(by / 20, timeStamp: Duration(milliseconds: 20 * i));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await g.up(timeStamp: const Duration(milliseconds: 420));
    await tester.pumpAndSettle();
  }

  testWidgets('a corner pulled steeply upward still turns', (tester) async {
    await pump(tester);
    await drag(tester, const Offset(590, 580), const Offset(-250, -520));
    expect(turns, [3]);
  });

  testWidgets('pinching sideways zooms and does not turn', (tester) async {
    await pump(tester);
    final a = await tester.startGesture(const Offset(370, 300), pointer: 1);
    final b = await tester.startGesture(const Offset(430, 300), pointer: 2);
    for (var i = 0; i < 20; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(turns, isEmpty);
    expect(zoom.value.getMaxScaleOnAxis(), greaterThan(1.5));
  });

  testWidgets('pinching with one thumb held still does not turn', (
    tester,
  ) async {
    await pump(tester);
    final a = await tester.startGesture(const Offset(520, 300), pointer: 1);
    final b = await tester.startGesture(const Offset(420, 300), pointer: 2);
    for (var i = 0; i < 20; i++) {
      await b.moveBy(const Offset(-12, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(turns, isEmpty);
    expect(zoom.value.getMaxScaleOnAxis(), greaterThan(1.5));
  });

  testWidgets('an interrupted drag puts the page back', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(const Offset(600, 500));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-30, 0));
      await tester.pump();
    }
    await g.cancel();
    await tester.pumpAndSettle();
    expect(
      tester.state<PageTurnerState>(find.byType(PageTurner)).turning,
      isFalse,
    );
    expect(turns, isEmpty);
  });
}
