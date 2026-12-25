# Pagely

A PDF reader for Android and iOS with a bookshelf home screen and a page curl that follows your finger,
in the spirit of SideBooks. It is a separate Flutter project and shares no code with Sip Water Buddy.

## What it does

- **Bookshelf**: add PDFs; the first page becomes the cover. Sort by recently read, title or date added.
  Long-press a book to rename or remove it.
- **Page curl**: drag from the top or bottom half and the corner follows your finger. Flick to turn,
  or let go early and the page falls back. Tap the left or right edge to turn.
- **Two pages** side by side in landscape, with the cover on its own.
- **Right-to-left binding** for manga and other right-bound books, set per book.
- Resumes at your last page, with a page slider (tap the middle) and pinch zoom.

## Run it

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (built with 3.50.4) and an
Android device or emulator, or a Mac with Xcode for iOS.

```bash
cd pdf-reader
flutter run
```

```bash
flutter build apk --release
```

```bash
flutter test
```

## Layout

| Path | Contents |
|---|---|
| `shaders/page_curl.frag` | The paper: a page wrapped around a cylinder, with shading and shadows |
| `lib/reader/curl_geometry.dart` | Where the page folds for a given finger position |
| `lib/reader/page_turner.dart` | Gestures and turn animation |
| `lib/shelf/` | Bookshelf screen |
| `lib/library/` | Imported files, reading positions, PDF rendering (PDFium via `pdfrx`) |

## Not yet

Folders on the shelf, zip/cbz comics, "Open with" from other apps, bookmarks, text search,
an app icon, and release signing.
