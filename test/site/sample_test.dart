import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/import/import_document.dart';
import 'package:sufler/site/sample.dart';
import 'package:sufler/storage/file_store.dart';
import 'package:sufler/storage/library.dart';

void main() {
  late Directory dir;
  late ScriptLibrary library;
  var loads = 0;

  Future<void> seed() => seedSample(library, importDocument, () async {
    loads++;
    return File(sampleAsset).readAsBytes();
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sufler_sample');
    library = ScriptLibrary(FileStore(dir));
    loads = 0;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('seeds the balcony scene with its roles', () async {
    await seed();

    final script = (await library.scripts()).single;
    expect(script.title, 'Romeo i Julia');
    expect(
      [for (final c in script.characters) c.name],
      ['Romeo', 'Julia', 'Marta'],
    );
    final spoken = [
      for (final l in script.lines)
        if (l.isSpoken) l,
    ];
    expect(spoken.first.speakers, ['romeo']);
    expect(spoken.first.text, startsWith('Drwi z blizn'));
    expect(spoken.last.speakers, ['romeo']);
    expect(spoken.last.text, contains('pomocy i rady udzieli'));
    expect(spoken.where((l) => l.speakers.single == 'julia'), isNotEmpty);
    expect(await library.startScriptId(), script.id);
  });

  test('a deleted sample stays deleted', () async {
    await seed();
    await library.deleteScript((await library.scripts()).single.id);

    await seed();

    expect(await library.scripts(), isEmpty);
    expect(loads, 1);
  });
}
