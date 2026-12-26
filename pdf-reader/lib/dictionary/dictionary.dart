import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'online_dictionary.dart';

class Definition {
  const Definition(this.part, this.text);
  final String part; // noun, verb, ...
  final String text;
}

class Entry {
  const Entry(this.word, this.definitions, {this.online = false});

  final bool online;

  /// The dictionary form, which may differ from the word looked up.
  final String word;
  final List<Definition> definitions;
}

/// The English dictionary bundled with the app (WordNet), with Wiktionary
/// behind it for words it does not have.
class Dictionary {
  Dictionary({AssetBundle? bundle, OnlineDictionary? online})
    : _bundle = bundle ?? rootBundle,
      _online = online ?? OnlineDictionary();

  final OnlineDictionary _online;

  final AssetBundle _bundle;
  final Map<String, Future<Map<String, String>>> _shards = {};

  static const _parts = {
    'n': 'noun',
    'v': 'verb',
    'a': 'adjective',
    'r': 'adverb',
  };

  /// Lower case, without surrounding punctuation or a possessive ending.
  static String normalize(String text) => text
      .toLowerCase()
      // PDFs often store letter pairs as one joined character.
      .replaceAll('\ufb00', 'ff')
      .replaceAll('\ufb01', 'fi')
      .replaceAll('\ufb02', 'fl')
      .replaceAll('\ufb03', 'ffi')
      .replaceAll('\ufb04', 'ffl')
      .replaceAll('\u00ad', '') // soft hyphen
      .replaceAll('\u2019', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '')
      .replaceAll(RegExp(r"'s$"), '');

  Future<Map<String, String>> _shard(String word) {
    final key = RegExp('^[a-z]').hasMatch(word) ? word[0] : '_';
    return _shards[key] ??= () async {
      final data = await _bundle.load('assets/dictionary/$key.txt.gz');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return compute(_parse, bytes);
    }();
  }

  static Map<String, String> _parse(Uint8List bytes) {
    final out = <String, String>{};
    for (final line in const LineSplitter().convert(
      utf8.decode(gzip.decode(bytes)),
    )) {
      final cut = line.indexOf('\t\t');
      if (cut > 0) out[line.substring(0, cut)] = line.substring(cut + 2);
    }
    return out;
  }

  /// Entries for the word itself and for the words it is a form of, so that
  /// "leaves" gives both "leaf" and "leave".
  ///
  /// With [online], a word not found here is asked of Wiktionary, which
  /// throws if it cannot be reached.
  Future<List<Entry>> lookup(String text, {bool online = false}) async {
    final word = normalize(text);
    if (word.isEmpty) return const [];
    final entries = <Entry>[];
    for (final candidate in baseForms(word)) {
      final raw = (await _shard(candidate))[candidate];
      if (raw == null) continue;
      entries.add(
        Entry(candidate, [
          for (final sense in raw.split('\t\t'))
            Definition(_parts[sense.substring(0, 1)]!, sense.substring(2)),
        ]),
      );
      if (entries.length == 3) break;
    }
    if (entries.isNotEmpty || !online) return entries;
    final found = await _online.lookup(word);
    if (found.isNotEmpty) return found;
    // Wiktionary titles are case sensitive: names start with a capital.
    final capitalised = word[0].toUpperCase() + word.substring(1);
    return capitalised == word ? found : _online.lookup(capitalised);
  }

  static const _irregular = {
    'am': 'be', 'is': 'be', 'are': 'be', 'was': 'be', 'were': 'be',
    'been': 'be', 'has': 'have', 'had': 'have', 'did': 'do', 'done': 'do',
    'went': 'go', 'gone': 'go', 'said': 'say', 'made': 'make', 'took': 'take',
    'taken': 'take', 'came': 'come', 'saw': 'see', 'seen': 'see',
    'got': 'get', 'gave': 'give', 'given': 'give', 'found': 'find',
    'thought': 'think', 'told': 'tell', 'became': 'become', 'left': 'leave',
    'felt': 'feel', 'brought': 'bring', 'began': 'begin', 'begun': 'begin',
    'kept': 'keep', 'held': 'hold', 'wrote': 'write', 'written': 'write',
    'stood': 'stand', 'heard': 'hear', 'meant': 'mean', 'met': 'meet',
    'ran': 'run', 'paid': 'pay', 'sat': 'sit', 'spoke': 'speak',
    'spoken': 'speak', 'led': 'lead', 'grew': 'grow', 'grown': 'grow',
    'lost': 'lose', 'fell': 'fall', 'fallen': 'fall', 'sent': 'send',
    'built': 'build', 'understood': 'understand', 'drew': 'draw',
    'drawn': 'draw', 'broke': 'break', 'broken': 'break', 'spent': 'spend',
    'rose': 'rise', 'risen': 'rise', 'drove': 'drive', 'driven': 'drive',
    'bought': 'buy', 'wore': 'wear', 'worn': 'wear', 'chose': 'choose',
    'chosen': 'choose', 'sought': 'seek', 'threw': 'throw',
    'thrown': 'throw', 'caught': 'catch', 'taught': 'teach', 'ate': 'eat',
    'eaten': 'eat', 'flew': 'fly', 'flown': 'fly', 'slept': 'sleep',
    'swam': 'swim', 'sang': 'sing', 'sung': 'sing', 'knew': 'know',
    'known': 'know', 'men': 'man', 'women': 'woman', 'children': 'child',
    'mice': 'mouse', 'feet': 'foot', 'teeth': 'tooth', 'geese': 'goose',
    'people': 'person', 'lives': 'life', 'knives': 'knife',
    'leaves': 'leaf', 'better': 'good', 'best': 'good', 'worse': 'bad',
    'worst': 'bad', //
  };

  /// The word followed by the forms it could be an inflection of.
  @visibleForTesting
  static List<String> baseForms(String word) {
    final forms = <String>{word};
    final irregular = _irregular[word];
    if (irregular != null) forms.add(irregular);
    const rules = [
      ('ies', 'y'), ('ves', 'f'), ('ches', 'ch'), ('shes', 'sh'), //
      ('ses', 's'), ('xes', 'x'), ('zes', 'z'), ('men', 'man'), ('s', ''),
      ('es', 'e'), ('es', ''), ('ied', 'y'), ('ed', 'e'), ('ed', ''),
      ('ing', 'e'), ('ing', ''), ('ier', 'y'), ('iest', 'y'), ('er', ''),
      ('er', 'e'), ('est', ''), ('est', 'e'), ('ly', ''),
    ];
    for (final (suffix, replacement) in rules) {
      if (word.length <= suffix.length + 1 || !word.endsWith(suffix)) continue;
      final stem = word.substring(0, word.length - suffix.length);
      forms.add('$stem$replacement');
      // running -> run, stopped -> stop
      if (replacement.isEmpty &&
          stem.length > 2 &&
          stem[stem.length - 1] == stem[stem.length - 2]) {
        forms.add(stem.substring(0, stem.length - 1));
      }
    }
    return forms.toList();
  }
}
