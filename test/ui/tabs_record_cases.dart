import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/model/role.dart';
import 'package:sufler/rehearsal/capture.dart';
import 'package:sufler/rehearsal/wav.dart';
import 'package:sufler/ui/labels.dart';

import '../rehearsal/fake_capture.dart';
import '../rehearsal/fixture.dart';
import 'fakes.dart';
import 'hub.dart';
import 'sections_nav.dart';

final _wolf = {const Role.character(wolf)};

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('phone: bottom tabs for scenes, songs, settings, tools', (
    tester,
  ) async {
    tester.usePhone();
    await openHub(tester, 'tabs', roles: _wolf);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(AppPlaces), findsNothing);
    expect(find.text('Scena 2'), findsOneWidget);
    expect(bySpoken(groupTempoText), findsNothing);
    await openTab(tester, 'Piosenki');
    expect(find.text('Scena 2'), findsNothing);
    await openSectionDetails(tester, 'Piosenka');
    expect(
      find.descendant(
        of: find.byKey(const Key('section-singers')),
        matching: find.text('Błystek'),
      ),
      findsOneWidget,
    );
    await closeSectionDetails(tester);
    await openTab(tester, 'Próba');
    expect(bySpoken(groupTempoText), findsOneWidget);
    await openTab(tester, 'Narzędzia');
    expect(bySpoken('Eksportuj talię Anki'), findsOneWidget);
  });

  testWidgets('desktop: the tabs are at the top instead', (tester) async {
    tester.useDesktop();
    await openHub(tester, 'tabs-wide', roles: _wolf);
    expect(find.byType(AppPlaces), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await openTab(tester, 'Próba');
    expect(bySpoken(groupTempoText), findsOneWidget);
  });

  testWidgets('one tap records a scene: auto-advance, meter, saved', (
    tester,
  ) async {
    tester.usePhone();
    final rig = await openHub(tester, 'rec-walk', roles: _wolf);
    await openSectionDetails(tester, 'Scena 1');
    await tester.tap(bySpoken('Nagraj czasy: Scena 1'));
    await _settle(tester);
    expect(bySpoken('Kwestia 1/2'), findsOneWidget);
    expect(find.text('Piaskowe Wilki nie jedzą Krasnali!'), findsOneWidget);
    rig.capture.level.value = 0.6;
    await tester.pump();
    final meter = tester.widget<LinearProgressIndicator>(
      find.byKey(const Key('level')),
    );
    expect(meter.value, 0.6);

    rig.capture.hear(take(2, 'piaskowe wilki nie jedzą krasnali'));
    await _settle(tester);
    expect(bySpoken('Kwestia 2/2'), findsOneWidget);
    expect(find.text('Naprawdę.'), findsOneWidget);
    expect(bySpoken('Zapisano kwestię 2: 2,0 s (+1 s pauzy)'), findsOneWidget);

    final wav = pcmToWav(Uint8List(16000 * 2), sampleRate: 16000);
    rig.capture.hear(
      CaptureResult(speechStart: 1, speechEnd: 2, transcript: 'x', audio: wav),
    );
    await _settle(tester);
    expect(bySpoken('Gotowe: zapisano 2 z 2'), findsOneWidget);
    final prefs = await tester.io(() => rig.library.loadPrefs('abc123'));
    expect(prefs.lineSeconds, {2: 3.0});
    expect(prefs.recordings.keys, [4]);
    await tester.tap(bySpoken('Zamknij'));
    await tester.pumpAndSettle();
    expect(bySpoken('Moje role'), findsOneWidget);
  });

  testWidgets('a skipped line is flagged; Stop ends the walk', (tester) async {
    tester.usePhone();
    final rig = await openHub(
      tester,
      'rec-skip',
      roles: _wolf,
      tab: 'Narzędzia',
    );
    await tester.tapVisible(bySpoken('Czasy i nagrania'));
    await tester.tap(bySpoken('Nagraj czasy'));
    await _settle(tester);
    expect(bySpoken('Kwestia 1/3'), findsOneWidget);
    rig.capture.hear(take(1.2, 'naprawdę'));
    await _settle(tester);
    expect(find.byKey(const Key('skip-warning')), findsOneWidget);
    await tester.tap(bySpoken('Tak, zapisz tam'));
    await _settle(tester);
    expect(bySpoken('Kwestia 3/3'), findsOneWidget);
    await tester.tap(bySpoken('Stop'));
    await _settle(tester);
    expect(bySpoken('Gotowe: zapisano 1 z 3'), findsOneWidget);
    final prefs = await tester.io(() => rig.library.loadPrefs('abc123'));
    expect(prefs.lineSeconds, {4: 2.2});
    expect(rig.capture.listening, isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(bySpoken('Pauza 2,2 s · ręcznie'), findsOneWidget);
  });
}
