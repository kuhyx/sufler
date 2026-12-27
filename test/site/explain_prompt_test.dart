import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/assist/explain_prompt.dart';
import 'package:sufler/import/import_document.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/site/sample.dart';

/// The PC's template: its system prompt and its question.
final _template = File('tts/sufler_tts/explain_prompt.txt')
    .readAsStringSync()
    .split('---USER---')
    .map((part) => part.trim())
    .toList();

/// The PC's question with [values] in place of its `$placeholders`.
String _filled(Map<String, String> values) => _template.last.replaceAllMapped(
  RegExp(r'\$(\w+)'),
  (m) => values[m[1]] ?? fail('nothing for ${m[0]}'),
);

void main() {
  test('the system prompt is the PC one, word for word', () {
    expect(_template, hasLength(2));
    expect(explainSystem, _template.first);
  });

  test('the question is the PC template, filled in', () {
    const Json payload = {
      'title': 'Sen',
      'selection': 'niebo',
      'line': {
        'speakers': ['Ala', 'Ola'],
        'text': 'To niebo.',
      },
      'before': [
        {
          'speakers': ['Ala'],
          'text': 'Raz.',
        },
        {'speakers': <String>[], 'text': 'Dwa.'},
      ],
      'after': [
        {
          'speakers': ['Ola'],
          'text': 'Trzy.',
        },
      ],
    };

    expect(
      explainUser(payload),
      _filled({
        'title': 'Sen',
        'before': 'Ala: Raz.\n(bez mówiącego): Dwa.',
        'line': 'Ala, Ola: To niebo.',
        'after': 'Ola: Trzy.',
        'selection': 'niebo',
      }),
    );
  });

  test('empty parts read as the PC fills them (build_prompt)', () {
    const Json payload = {
      'title': '',
      'selection': 'Ach',
      'line': {'speakers': <String>[], 'text': 'Ach!'},
      'before': <Json>[],
      'after': <Json>[],
    };

    expect(
      explainUser(payload),
      _filled({
        'title': 'bez tytułu',
        'before': '(brak)',
        'line': '(bez mówiącego): Ach!',
        'after': '(brak)',
        'selection': 'Ach',
      }),
    );
  });

  test('the copied prompt is the PC prompt, filled in', () async {
    final script = await importDocument(
      fileName: 'a.txt',
      bytes: await File(sampleAsset).readAsBytes(),
    );
    final index = script.lines.indexWhere((l) => l.text == 'Ach!');

    final prompt = explainPrompt(script, index, ' Ach ');

    expect(prompt, startsWith('${_template.first}\n\n'));
    expect(prompt, contains('Sztuka: „Romeo i Julia”.'));
    expect(prompt, contains('Kwestia, której się uczę:\nJulia: Ach!'));
    expect(prompt, contains('fragment tej kwestii: „Ach”'));
    expect(prompt, endsWith(_template.last.split('\n').last));
    expect(prompt, isNot(contains(r'$')));
  });
}
