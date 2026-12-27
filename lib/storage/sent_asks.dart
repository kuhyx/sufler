import 'package:sufler/model/json.dart';
import 'package:sufler/storage/store.dart';

final _writes = Expando<Map<String, Future<void>>>();

/// Where each unanswered "Zapytaj Claude" question of a script was sent,
/// under `sent/<scriptId>`: `<line>/<words>` to `{rid}` (the PC) or
/// `{phone: id}`, with the phone's answer (`text`, `by`) from the moment it
/// is there until its note is saved. Never run twice, also over a restart.
extension SentAsks on Store {
  /// Where question [ask] (`<line>/<words>`) of script [id] was sent.
  Future<Json?> sentAsk(String id, String ask) async =>
      (await readJson('sent/$id'))?[ask] as Json?;

  /// Remembers [entry] for [ask]; null forgets it.
  Future<void> rememberSentAsk(String id, String ask, Json? entry) =>
      _change(id, (all) => {...all, ask: entry});

  /// Moves script [id]'s entries to new line indices after a re-parse
  /// ([map]: old index -> new); one whose line is gone is dropped.
  Future<void> moveSentAsks(String id, Map<int, int> map) => _change(id, (all) {
    final moved = <String, Object?>{};
    for (final MapEntry(:key, :value) in all.entries) {
      final cut = key.indexOf('/');
      final to = map[int.parse(key.substring(0, cut))];
      if (to != null) moved['$to${key.substring(cut)}'] = value;
    }
    return moved;
  });

  Future<void> _change(String id, Json Function(Json) change) {
    Future<void> run() async {
      final next = {...change(await readJson('sent/$id') ?? const {})}
        ..removeWhere((_, entry) => entry == null);
      await (next.isEmpty ? delete('sent/$id') : writeJson('sent/$id', next));
    }

    final chain = _writes[this] ??= {};
    final result = (chain[id] ?? Future<void>.value()).then((_) => run());
    chain[id] = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
