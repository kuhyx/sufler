/// The explanation prompt for a chat of the visitor's own: the public site has
/// no PC to ask. The wording is `tts/sufler_tts/explain_prompt.txt`, kept in
/// step by `test/assist/explain_prompt_test.dart`.
library;

import 'package:sufler/assist/assist_payload.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/model/script.dart';

const _system = '''
Jesteś suflerem i trenerem pamięci aktora amatora, który uczy się roli na pamięć. Odpowiadasz wyłącznie po polsku, zwięźle, zwykłym tekstem: bez nagłówków, bez pogrubień, bez wstępów i bez pytań do aktora.''';

/// The same question the PC would send, as one text to paste into a chat.
String explainPrompt(Script script, int index, String selection) {
  final p = explainPayload(script, index, selection);
  String render(Object? line) {
    final l = line! as Json;
    final who = (l['speakers']! as List<Object?>).join(', ');
    return '${who.isEmpty ? '(bez mówiącego)' : who}: ${l['text']}';
  }

  String block(Object? lines) {
    final out = (lines! as List<Object?>).map(render).join('\n');
    return out.isEmpty ? '(brak)' : out;
  }

  final title = p['title']! as String;
  return '''
$_system

Sztuka: „${title.isEmpty ? 'bez tytułu' : title}”.

Kwestie przed:
${block(p['before'])}

Kwestia, której się uczę:
${render(p['line'])}

Kwestie po:
${block(p['after'])}

Zaznaczony fragment tej kwestii: „${p['selection']}”

Odpowiedz w najwyżej ok. 150 słowach, w tym układzie:
- najpierw jeden krótki akapit: co ten fragment znaczy w tym miejscu sztuki (1–3 zdania; dziwne lub stare słowa objaśnij);
- potem 2–3 krótkie mnemotechniki ponumerowane 1., 2., 3., które pomogą zapamiętać dokładne brzmienie fragmentu i to, po czym on pada (skojarzenie, obraz, rytm, pierwsze litery).''';
}
