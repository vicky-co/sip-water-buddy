import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pagely/dictionary/dictionary.dart';
import 'package:pagely/dictionary/online_dictionary.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Uri> asked;
  Dictionary dictionary(int status, [String body = '']) {
    asked = [];
    return Dictionary(
      online: OnlineDictionary(
        fetch: (url) async {
          asked.add(url);
          return (status, body);
        },
      ),
    );
  }

  const answer =
      '{"en":[{"partOfSpeech":"Conjunction","definitions":['
      '{"definition":""},'
      '{"definition":"<a href=\\"/wiki/by\\">By</a> or for the cause &amp; '
      'reason<ol><li>sub-sense</li></ol>"}]}],"fr":[]}';

  test('a word found offline is never sent out', () async {
    await dictionary(200, answer).lookup('island', online: true);
    expect(asked, isEmpty);
  });

  test('a missing word is sent, alone, and its answer cleaned up', () async {
    final found = await dictionary(
      200,
      answer,
    ).lookup('"Because,"', online: true);
    expect(
      asked.single.toString(),
      'https://en.wiktionary.org/api/rest_v1/page/definition/because',
    );
    expect(found.single.online, isTrue);
    expect(found.single.definitions.single.part, 'conjunction');
    expect(
      found.single.definitions.single.text,
      'By or for the cause & reason',
    );
  });

  test('nothing is sent when online lookup is off', () async {
    expect(await dictionary(200, answer).lookup('because'), isEmpty);
    expect(asked, isEmpty);
  });

  test('an unknown word is empty; a server failure is an error', () async {
    expect(await dictionary(404).lookup('zzqxv', online: true), isEmpty);
    expect(asked, hasLength(2)); // as typed, then capitalised
    await expectLater(
      dictionary(503).lookup('zzqxv', online: true),
      throwsA(isA<HttpException>()),
    );
  });
}
