import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'library/library_store.dart';
import 'shelf/shelf_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final docs = await getApplicationDocumentsDirectory();
  final store = LibraryStore(Directory(p.join(docs.path, 'pagely')));
  await store.load();
  runApp(PagelyApp(store: store));
}

class PagelyApp extends StatelessWidget {
  const PagelyApp({super.key, required this.store});

  final LibraryStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pagely',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF9A6738)),
      home: ShelfScreen(store: store),
    );
  }
}
