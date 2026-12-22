import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/assist/explain_prompt.dart';
import 'package:sufler/import/import_document.dart';
import 'package:sufler/site/sample.dart';

void main() {
  test('the copied prompt is the PC prompt, filled in', () async {
    final script = await importDocument(
      fileName: 'a.txt',
      bytes: await File(sampleAsset).readAsBytes(),
    );
    final index = script.lines.indexWhere((l) => l.text == 'Ach!');
    final template = File('tts/sufler_tts/explain_prompt.txt')
        .readAsStringSync()
        .split('---USER---');

    final prompt = explainPrompt(script, index, ' Ach ');

    expect(prompt, startsWith(template.first.trim()));
    expect(prompt, contains('Sztuka: „Romeo i Julia”.'));
    expect(prompt, contains('Kwestia, której się uczę:\nJulia: Ach!'));
    expect(prompt, contains('fragment tej kwestii: „Ach”'));
    expect(prompt, endsWith(template.last.trim().split('\n').last));
    expect(prompt, isNot(contains(r'$')));
  });
}
