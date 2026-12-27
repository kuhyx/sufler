/// An explanation asked of the phone itself (the claude-phone app, through
/// `phone_claude`): the prompts, and its failures in the actor's words.
library;

import 'package:phone_claude/phone_claude.dart';
import 'package:sufler/assist/assist_error.dart';
import 'package:sufler/assist/explain_prompt.dart';
import 'package:sufler/model/json.dart';

const _cut = 600;

String _short(Object? text) {
  final s = '${text ?? ''}';
  return s.length > _cut ? s.substring(0, _cut) : s;
}

/// The question for [payload] (`explainPayload`) under request [id].
PhoneAsk explainAsk(Json payload, String id) {
  final before = payload['before']! as List<Object?>;
  const task =
      'Wyjaśnij, co znaczy ten fragment, i podaj jeden sposób, żeby go '
      'zapamiętać.';
  return PhoneAsk(
    id: id,
    system: explainSystem,
    prompt: explainUser(payload),
    local: PhoneLocal(
      system:
          'Pomagasz aktorowi uczyć się roli. Odpowiadasz po polsku, krótko.',
      prompt: [
        'Sztuka: „${_short(payload['title'])}”.',
        if (before.isNotEmpty)
          'Przedtem: ${_short((before.last! as Json)['text'])}',
        'Kwestia: ${_short((payload['line']! as Json)['text'])}',
        'Fragment: „${_short(payload['selection'])}”',
        task,
      ].join('\n'),
    ),
  );
}

/// [failure] as a sentence that says what to do.
String phoneFailureText(PhoneClaudeException failure) {
  final resets = failure.resetsAt?.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  String until(DateTime? at) =>
      at == null ? '' : ' do ${two(at.hour)}:${two(at.minute)}';
  return switch (failure.code) {
    'not_logged_in' => 'Telefon: otwórz aplikację Claude i zaloguj się.',
    'not_set_up' => 'Telefon: otwórz aplikację Claude i dokończ instalację.',
    'limit' =>
      'Telefon: limit Claude wyczerpany'
          '${until(resets)} — spróbuj później.',
    'offline' => 'Telefon nie ma internetu — włącz go.',
    'no_local_model' =>
      'Telefon nie ma małego modelu: pobierze się przez Wi-Fi (4 GB wolne).',
    'not_allowed' =>
      'Aplikacja Claude odrzuca Suflera: zainstaluj wydaną wersję.',
    'busy_update' => 'Aplikacja Claude się aktualizuje — spróbuj za chwilę.',
    _ => 'Telefon nie odpowiedział (${failure.code}) — spróbuj ponownie.',
  };
}

/// Asks the phone under [id]; throws [PhoneFailed].
Future<PhoneAnswer> explainOnPhone(
  PhoneClaude phone,
  Json payload,
  String id,
) async {
  final PhoneAnswer answer;
  try {
    answer = await phone.ask(explainAsk(payload, id));
  } on PhoneClaudeException catch (e) {
    throw PhoneFailed(
      phoneFailureText(e),
      mayStillRun: e.code == 'disconnected' || e.code == 'timeout',
    );
  }
  if (answer.text.trim().isEmpty) {
    throw const PhoneFailed('Telefon dał pustą odpowiedź — spróbuj ponownie.');
  }
  return answer;
}
