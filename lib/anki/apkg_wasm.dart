// coverage:ignore-file
// Browser glue around sqlite3 wasm; the rows are tested natively.
import 'dart:typed_data';

import 'package:sqlite3/wasm.dart';
import 'package:sufler/anki/anki_deck.dart';
import 'package:sufler/anki/apkg_collection.dart';

const _path = '/collection.anki2';

/// Writes [deck] as `.apkg` bytes in the browser, with the `sqlite3.wasm`
/// served beside the page (scripts/build_site_app.sh puts it there).
Future<Uint8List> writeApkgInBrowser(AnkiDeck deck, {Uri? wasm}) async {
  final sqlite = await WasmSqlite3.loadFromUrl(
    wasm ?? Uri.base.resolve('sqlite3.wasm'),
  );
  final files = InMemoryFileSystem();
  sqlite.registerVirtualFileSystem(files, makeDefault: true);
  final db = sqlite.open(_path);
  try {
    fillCollection(db, deck, DateTime.now());
  } finally {
    db.close();
  }
  return zipApkg(deck, Uint8List.fromList(files.fileData[_path]!));
}
