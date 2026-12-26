import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/library/library_store.dart';
import 'package:pagely/shelf/shelf_screen.dart';

void main() {
  testWidgets('books grow and shrink with the shelf size', (tester) async {
    late Directory dir;
    late LibraryStore store;
    await tester.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('shelf');
      final pdf = File('${dir.path}/a.pdf')..writeAsStringSync('x');
      store = LibraryStore(dir);
      await store.load();
      await store.add(pdf.path, name: 'One.pdf');
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ShelfScreen(store: store)));
    await tester.pump();

    Future<double> width(int columns, int rows) async {
      await tester.runAsync(() => store.setShelfLayout(columns, rows));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final book = find.descendant(
        of: find.byType(FittedBox).first,
        matching: find.byType(Stack),
      );
      return tester.getRect(book.first).width;
    }

    final auto = await width(0, 0);
    final big = await width(2, 3);
    final small = await width(6, 3);
    final short = await width(2, 6);
    expect(big, greaterThan(auto));
    expect(small, lessThan(auto));
    expect(short, lessThan(big));

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shelf size'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () async => tester.tap(find.byTooltip('More: Books per row')),
    );
    await tester.pump();
    expect(store.columns, 3);
  });

  testWidgets('drag to rearrange, hold to select', (tester) async {
    late Directory dir;
    late LibraryStore store;
    await tester.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('shelf');
      final pdf = File('${dir.path}/a.pdf')..writeAsStringSync('x');
      store = LibraryStore(dir);
      await store.load();
      for (final name in ['A', 'B', 'C']) {
        await store.add(pdf.path, name: '$name.pdf');
      }
      store.sort = ShelfSort.title;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    addTearDown(() async {
      // Let queued writes land before the folder goes.
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Left for the system to clear.
      }
    });
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ShelfScreen(store: store)));
    await tester.pump();

    // Each title is on its cover and on the shelf; the cover comes first.
    Offset at(String title) => tester.getCenter(find.text(title).first);
    Future<void> hold(String title, [String? to]) async {
      final gesture = await tester.startGesture(at(title));
      await tester.pump(const Duration(milliseconds: 600));
      if (to != null) {
        await gesture.moveTo(at(to));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await hold('A', 'C');
    expect([for (final b in store.books) b.title], ['B', 'C', 'A']);
    expect(find.text('Library'), findsOneWidget);

    await hold('B');
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byTooltip('Rename'), findsOneWidget);
    await tester.tap(find.text('C').first);
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byTooltip('Rename'), findsNothing);

    // Dragging one of the selection takes both.
    await hold('B', 'A');
    expect([for (final b in store.books) b.title], ['A', 'B', 'C']);
    await tester.tap(find.byTooltip('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsOneWidget);
  });
}
