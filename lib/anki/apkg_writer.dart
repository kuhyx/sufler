/// Writes an [AnkiDeck] as an Anki `.apkg` (ver-11 collection in a zip).
///
/// Ported from lyricanki's `ApkgWriter`, with two changes that matter:
/// every id is derived from the card's key / deck name ([stableId]) instead of
/// the clock, so a re-import updates notes in place; and the `media` map is
/// real (zip entries `0`, `1`, ... named by the map), for cue audio.
///
/// Uses `dart:io` + sqlite3, so it runs on Android and in the desktop
/// wrapper; the web app posts its deck to the wrapper instead, and the public
/// site writes it with sqlite3 wasm (`apkg_wasm.dart`).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';
import 'package:sufler/anki/anki_deck.dart';
import 'package:sufler/anki/apkg_collection.dart';

export 'package:sufler/anki/apkg_collection.dart' show deckIdFor;

/// Builds the `.apkg` bytes for [deck]. [now] stamps modification times only.
Uint8List writeApkg(AnkiDeck deck, {DateTime? now}) =>
    zipApkg(deck, _buildCollection(deck, now ?? DateTime.now()));

/// sqlite3 has no in-memory serialise binding here, so the collection is
/// built in a temporary directory and read back (proven on Android in
/// lyricanki).
Uint8List _buildCollection(AnkiDeck deck, DateTime now) {
  final dir = Directory.systemTemp.createTempSync('sufler_apkg');
  final path = '${dir.path}/collection.anki2';
  try {
    final db = sqlite3.open(path);
    try {
      fillCollection(db, deck, now);
    } finally {
      db.close();
    }
    return File(path).readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}
