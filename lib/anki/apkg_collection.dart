/// The parts of the `.apkg` writer that need no file system: the collection's
/// rows (on any sqlite3, native or wasm) and the zip around it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqlite3/common.dart';
import 'package:sufler/anki/anki_deck.dart';
import 'package:sufler/anki/anki_ids.dart';
import 'package:sufler/anki/collection_config.dart';
import 'package:sufler/anki/collection_schema.dart';

/// Zips [deck]'s media around the finished [collection] database.
Uint8List zipApkg(AnkiDeck deck, Uint8List collection) {
  final archive = Archive();
  archive.addFile(
    ArchiveFile('collection.anki2', collection.length, collection),
  );
  final mediaMap = <String, String>{};
  var n = 0;
  for (final entry in deck.media.entries) {
    final name = '${n++}';
    mediaMap[name] = entry.key;
    archive.addFile(ArchiveFile(name, entry.value.length, entry.value));
  }
  // Anki rejects an archive without the `media` entry, even an empty one.
  final media = utf8.encode(jsonEncode(mediaMap));
  archive.addFile(ArchiveFile('media', media.length, media));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Deck id for a full deck [name].
int deckIdFor(String name) => stableId('deck|$name');

/// Every deck the cards need, parents included ("A::B" also needs "A").
Map<int, String> _deckTree(AnkiDeck deck) {
  final names = <String>{deck.title};
  for (final card in deck.cards) {
    final parts = card.deck.split('::');
    for (var i = 1; i <= parts.length; i++) {
      names.add(parts.take(i).join('::'));
    }
  }
  return {for (final name in names) deckIdFor(name): name};
}

/// Creates the schema in the empty [db] and writes [deck] into it.
void fillCollection(CommonDatabase db, AnkiDeck deck, DateTime now) {
  db.execute(collectionSchema);
  _insertCollectionRow(db, deck, now);
  _insertNotes(db, deck.cards, now);
}

void _insertCollectionRow(CommonDatabase db, AnkiDeck deck, DateTime now) {
  final nowMs = now.millisecondsSinceEpoch;
  // Creation time is in seconds, everything else in milliseconds.
  db.execute(
    'INSERT INTO col (id, crt, mod, scm, ver, dty, usn, ls, conf, models, '
    'decks, dconf, tags) VALUES (1, ?, ?, ?, ?, 0, 0, 0, ?, ?, ?, ?, ?)',
    <Object?>[
      nowMs ~/ 1000,
      nowMs,
      nowMs,
      ankiSchemaVersion,
      buildConfJson(),
      buildModelsJson(defaultDeck: deckIdFor(deck.title)),
      buildDecksJson(_deckTree(deck)),
      buildDconfJson(),
      '{}',
    ],
  );
}

void _insertNotes(CommonDatabase db, List<AnkiCard> cards, DateTime now) {
  final nowSeconds = now.millisecondsSinceEpoch ~/ 1000;
  final noteStmt = db.prepare(
    'INSERT INTO notes (id, guid, mid, mod, usn, tags, flds, sfld, csum, '
    'flags, data) VALUES (?, ?, ?, ?, -1, ?, ?, ?, ?, 0, ?)',
  );
  final cardStmt = db.prepare(
    'INSERT INTO cards (id, nid, did, ord, mod, usn, type, queue, due, ivl, '
    'factor, reps, lapses, left, odue, odid, flags, data) '
    'VALUES (?, ?, ?, 0, ?, -1, 0, 0, ?, 0, 0, 0, 0, 0, 0, 0, 0, ?)',
  );
  try {
    for (var i = 0; i < cards.length; i++) {
      final card = cards[i];
      final noteId = stableId('note|${card.key}');
      noteStmt.execute(<Object?>[
        noteId,
        guidFor(card.key),
        modelId,
        nowSeconds,
        'sufler',
        [card.front, card.back].join(fieldSeparator),
        card.front,
        csumFor(card.front),
        '',
      ]);
      // New card (type 0, queue 0); due = position, so study order follows
      // the script.
      cardStmt.execute(<Object?>[
        stableId('card|${card.key}'),
        noteId,
        deckIdFor(card.deck),
        nowSeconds,
        i,
        '',
      ]);
    }
  } finally {
    noteStmt.close();
    cardStmt.close();
  }
}
