import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'library/library_store.dart';
import 'shelf/shelf_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'WordNet 3.0',
    ], await rootBundle.loadString('assets/dictionary/LICENSE.txt'));
  });
  final docs = await getApplicationDocumentsDirectory();
  final store = LibraryStore(Directory(p.join(docs.path, 'pagely')));
  await store.load();
  runApp(PagelyApp(store: store));
}

class PagelyApp extends StatelessWidget {
  const PagelyApp({super.key, required this.store});

  final LibraryStore store;

  // Warm, quiet neutrals, so that pages and covers are what stand out.
  static final theme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF8A6F55),
      dynamicSchemeVariant: DynamicSchemeVariant.neutral,
      surface: const Color(0xFFFAF8F5),
    ),
    chipTheme: const ChipThemeData(
      showCheckmark: false,
      side: BorderSide(color: Color(0x1F000000)),
      shape: StadiumBorder(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Emberleaf',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: ShelfScreen(store: store),
    );
  }
}
