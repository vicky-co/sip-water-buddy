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
}
