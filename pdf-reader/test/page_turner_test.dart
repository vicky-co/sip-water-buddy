import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/reader/page_turner.dart';

void main() {
  Future<List<int>> pump(WidgetTester tester, {bool rtl = false}) async {
    final program = (await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/page_curl.frag'),
    ))!;
    final turns = <int>[];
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
            rightToLeft: rtl,
            onSpreadChanged: (s) => setState(() => turns.add(spread = s)),
          ),
        ),
      ),
    );
    return turns;
  }

  testWidgets('swiping turns forward and back', (tester) async {
    final turns = await pump(tester);
    await tester.fling(find.byType(PageTurner), const Offset(-500, 0), 1500);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(PageTurner), const Offset(500, 0), 1500);
    await tester.pumpAndSettle();
    expect(turns, [3, 2]);
  });

  testWidgets('a short, slow drag lets the page fall back', (tester) async {
    final turns = await pump(tester);
    await tester.timedDrag(
      find.byType(PageTurner),
      const Offset(-60, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(turns, isEmpty);
  });

  testWidgets('edge taps turn, mirrored for right-bound books', (tester) async {
    final turns = await pump(tester, rtl: true);
    await tester.tapAt(const Offset(40, 300));
    await tester.pumpAndSettle();
    expect(turns, [3]);
  });
}
