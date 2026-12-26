import 'dart:io';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

import '../text/page_text.dart';

/// Renders pages of one open PDF to images.
class PdfSource {
  PdfSource._(this._doc);

  static Future<PdfSource> open(File file) async =>
      PdfSource._(await PdfDocument.openFile(file.path));

  final PdfDocument _doc;

  int get pageCount => _doc.pages.length;

  double aspectOf(int index) {
    final page = _doc.pages[index];
    return page.width / page.height;
  }

  /// The page fitted inside [width] x [height] pixels, on white.
  Future<ui.Image?> render(int index, double width, double height) async {
    final page = _doc.pages[index];
    final scale = width / page.width < height / page.height
        ? width / page.width
        : height / page.height;
    final w = page.width * scale, h = page.height * scale;
    final raw = await page.render(
      width: w.round(),
      height: h.round(),
      fullWidth: w,
      fullHeight: h,
      backgroundColor: 0xffffffff,
    );
    if (raw == null) return null;
    try {
      return await raw.createImage();
    } finally {
      raw.dispose();
    }
  }

  /// The page's text layer; empty for scanned pages.
  Future<PageText> text(int index) async {
    final page = _doc.pages[index];
    final raw = await page.loadStructuredText();
    return PageText(raw.fullText, [
      for (final box in raw.charRects) _fraction(box, page),
    ]);
  }

  static ui.Rect _fraction(PdfRect box, PdfPage page) {
    final r = box.toRect(page: page);
    return ui.Rect.fromLTRB(
      r.left / page.width,
      r.top / page.height,
      r.right / page.width,
      r.bottom / page.height,
    );
  }

  Future<void> dispose() => _doc.dispose();
}

/// Renders the first page of [pdf] to [cover] and returns the page count.
Future<int> makeCover(File pdf, File cover) async {
  final source = await PdfSource.open(pdf);
  try {
    final image = await source.render(0, 360, 520);
    if (image != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await cover.writeAsBytes(png!.buffer.asUint8List());
    }
    return source.pageCount;
  } finally {
    await source.dispose();
  }
}
