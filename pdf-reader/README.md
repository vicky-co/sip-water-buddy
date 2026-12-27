# Emberleaf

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
- **Bookmarks**: tap the middle of a page, then the ribbon.
- **Highlights** in four colours: long-press a word, drag the handles to cover more, pick a colour.
  Tap a highlight to recolour or remove it.
- **Meaning** of a word or short phrase, shown on the page, from a bundled offline English dictionary.
  Words it lacks are looked up on Wiktionary: only the word is sent, and a switch in the dictionary screen turns this off.
- **Dictionary**: save words with their meanings. Each book has its own list, and the shelf has one
  for all books, with the book, page and sentence each word came from.
- **Ask AI**: a conversation about the book, or anything else, with Claude, Gemini or ChatGPT.
  Connect your own API key for any of them; usage is billed to it. It shares only the pages
  you have read unless you confirm sharing the whole PDF. Extracted text and the conversation are
  kept per book, a separate conversation for each assistant, and repeated requests use prompt caching. Nothing is sent until you press send
  (connecting and measuring the whole PDF only count tokens).
- **What leaves the phone:** a word you look up that the built-in dictionary lacks (to Wiktionary,
  and you can switch that off), and what you ask: your question, that assistant's conversation, the
  shared page text and your page number (only to the assistant selected). The key goes to its own
  provider. **Send to Claude app** hands the same kind of text to that app. Android backup and device transfer are turned off, so uninstalling loses the library.
- The AI opens in a floating window over the page: drag it by its header, resize it from the top left corner,
  or shrink it to a bubble. Speak a question (Android's on-device recognition only, Android 12+),
  or tap a ready one.
- **Reading view** (in the reader's top bar): focus mode keeps the screen on, hides everything but
  the page and, if you allow it, turns on Do Not Disturb. Paper page draws warm e-reader colours.
- **Set zoom**: pinch into part of a page and set it; every page of that book then opens there.
- **Shelf**: hold a book and drag it to rearrange, or hold and let go to select several.
- **Send to Claude app** (Android): opens your question and pages in the installed Claude app, on
  your own Claude plan, with no API key. You choose the pages read or the whole PDF each time.
- One screen per book lists its highlights, bookmarks and words; tap one to jump there.
  Open it from the reader's top bar or by long-pressing the book.

Highlighting and meanings need a PDF with a text layer; scanned pages have none.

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
| `lib/shelf/` | Bookshelf and all-books dictionary |
| `lib/notes/`, `lib/text/` | Bookmarks, highlights, saved words and text selection |
| `lib/dictionary/`, `tool/build_dictionary.py` | Offline dictionary and how its assets are built |
| `lib/library/` | Imported files, reading positions, PDF rendering (PDFium via `pdfrx`) |

## Not yet

Folders on the shelf, zip/cbz comics, "Open with" from other apps, text search, OCR, other dictionary languages,
an app icon, and release signing.

## Credits

Meanings come from [WordNet 3.0](https://wordnet.princeton.edu/), Copyright Princeton University;
its licence is in `assets/dictionary/LICENSE.txt`.
Online definitions come from [Wiktionary](https://en.wiktionary.org/), CC BY-SA.
