import 'dart:typed_data';

import 'package:sufler/storage/library.dart';
import 'package:sufler/storage/reparse.dart';
import 'package:sufler/ui/services.dart';

/// The bundled sample: a public-domain scene (Romeo i Julia, Akt II scena 2,
/// tr. Józef Paszkowski, d. 1861).
const sampleAsset = 'assets/sample/romeo_i_julia.txt';

const _seeded = 'site/seeded';

/// On the very first visit puts the sample play into an empty library. A
/// sample the visitor deleted stays deleted.
Future<void> seedSample(
  ScriptLibrary library,
  DocImporter importDocument,
  Future<Uint8List> Function() load,
) async {
  if (await library.store.readJson(_seeded) != null) return;
  if ((await library.scripts()).isEmpty) {
    final bytes = await load();
    final script = await importDocument(
      fileName: 'Romeo i Julia.txt',
      bytes: bytes,
    );
    await library.saveSource(script.id, bytes);
    await library.saveScript(script);
    await library.saveMeta(script);
    await library.rememberScript(script.id);
  }
  await library.store.writeJson(_seeded, {'done': true});
}
