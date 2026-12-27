import 'dart:convert';
import 'dart:io';

import 'dictionary.dart';

/// Status code and body of a GET request.
typedef Fetch = Future<(int, String)> Function(Uri url);

/// Definitions from Wiktionary, for words the bundled dictionary lacks.
///
/// Apart from Ask AI, this is the only part of the app that uses the network, and the word being
/// looked up is the only thing it sends.
class OnlineDictionary {
  OnlineDictionary({Fetch? fetch}) : _fetch = fetch ?? _get;

  final Fetch _fetch;

  static Future<(int, String)> _get(Uri url) async {
    final client = HttpClient()
      ..userAgent = 'Emberleaf/1.0 (PDF reader app)'
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      return await () async {
        final response = await (await client.getUrl(url)).close();
        return (response.statusCode, await utf8.decodeStream(response));
      }().timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }

  /// Empty when Wiktionary has no English entry; throws if it can't be asked.
  Future<List<Entry>> lookup(String word) async {
    final (status, body) = await _fetch(
      Uri.https(
        'en.wiktionary.org',
        '/api/rest_v1/page/definition/${word.replaceAll(' ', '_')}',
      ),
    );
    if (status == 404) return const [];
    if (status != 200) throw HttpException('Wiktionary answered $status');
    return parse(word, body);
  }

  static List<Entry> parse(String word, String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final definitions = <Definition>[];
    for (final section in (json['en'] as List?) ?? const []) {
      final part = (section['partOfSpeech'] as String? ?? '').toLowerCase();
      var taken = 0;
      for (final d in (section['definitions'] as List?) ?? const []) {
        final text = plainText(d['definition'] as String? ?? '');
        if (text.isEmpty) continue;
        definitions.add(Definition(part, text));
        if (++taken == 3) break;
      }
    }
    return definitions.isEmpty
        ? const []
        : [Entry(word, definitions, online: true)];
  }

  static String plainText(String html) {
    const named = {
      'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'",
      'nbsp': ' ', //
    };
    return html
        .replaceAll(RegExp(r'<(style|script)[^>]*>.*?</\1>', dotAll: true), '')
        // Sub-senses come as nested lists; keep only the sense itself.
        .replaceAll(RegExp(r'<(ol|ul)[^>]*>.*</\1>', dotAll: true), '')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|\w+);'), (m) {
          final name = m[1]!;
          if (!name.startsWith('#')) return named[name] ?? m[0]!;
          final code = name.startsWith('#x')
              ? int.tryParse(name.substring(2), radix: 16)
              : int.tryParse(name.substring(1));
          return code == null || code > 0x10FFFF
              ? m[0]!
              : String.fromCharCode(code);
        })
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
