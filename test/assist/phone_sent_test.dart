import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:sufler/assist/phone_explainer.dart';
import 'package:sufler/storage/idb_store.dart';
import 'package:sufler/storage/sent_asks.dart';

void main() {
  test('every failure says what to do', () {
    String say(String code, [DateTime? at]) =>
        phoneFailureText(PhoneClaudeException(code, '', at));
    expect(say('not_set_up'), contains('instalację'));
    expect(say('limit'), 'Telefon: limit Claude wyczerpany — spróbuj później.');
    expect(say('limit', DateTime(2027, 1, 1, 7, 5)), contains('do 07:05'));
    expect(say('no_local_model'), contains('Wi-Fi'));
    expect(say('not_allowed'), contains('wydaną'));
    expect(say('busy_update'), contains('aktualizuje'));
    expect(say('model_error'), contains('model_error'));
  });

  test(
    'a re-parse moves where a question was sent, a gone line goes',
    () async {
      final store = IdbStore(idbFactoryMemory, dbName: 'sent-asks');
      await store.rememberSentAsk('x', '1/a/b', {'rid': 'one'});
      await store.rememberSentAsk('x', '2/c', {'rid': 'two'});
      await store.moveSentAsks('x', {1: 4});
      expect(await store.readJson('sent/x'), {
        '4/a/b': {'rid': 'one'},
      });
    },
  );
}
