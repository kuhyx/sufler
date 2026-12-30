import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/model/role.dart';

import '../rehearsal/fixture.dart';
import 'fakes.dart';
import 'hub.dart';

void main() {
  testWidgets('custom range: tap first and last line', (tester) async {
    tester.usePhone();
    await openHub(tester, 'custom', roles: {const Role.character(wolf)});
    await tester.tapVisible(bySpoken('Własny zakres…'));
    expect(bySpoken('Stuknij pierwszą kwestię.'), findsOneWidget);
    await tester.tap(find.text('No dobrze.'));
    await tester.pump();
    expect(bySpoken('Od 5. Stuknij ostatnią kwestię.'), findsOneWidget);
    await tester.tap(find.text('Naprawdę.'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('4–5'), findsOneWidget);
    expect(bySpoken('Twoja kwestia'), findsOneWidget);
    await leaveRehearsal(tester);
  });

  testWidgets('cumulative from a scene start up to a line', (tester) async {
    tester.usePhone();
    final rig = await openHub(
      tester,
      'cumulative',
      roles: {const Role.character(wolf)},
    );
    await tester.tapVisible(bySpoken('Narastająco…'));
    await tester.tap(find.byKey(const Key('cumulative-from')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Scena 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Koniec!'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('6–10'), findsOneWidget);
    expect(rig.speech.said.first, 'La la la');
    await leaveRehearsal(tester);
  });
}
