import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sufler/ui/lookup_sheet.dart';
import 'package:sufler/ui/lookup_text.dart';

void main() {
  testWidgets('copies the question and saves the pasted answer', (t) async {
    final copied = <Object?>[];
    final kept = <(String, String)>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map<Object?, Object?>)['text']);
        }
        return null;
      },
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LookupSheet(
            pick: const LookupPick(
              word: 'lunę',
              sentence: 'Zgładź lunę.',
              offset: 0,
            ),
            openLink: (_) async {},
            ask: (_) => throw StateError('no PC'),
            prompt: (words) => 'pytanie o $words',
            keep: (words, answer) async => kept.add((words, answer)),
          ),
        ),
      ),
    );

    await t.tap(find.byKey(const Key('lookup-claude')));
    await t.pump();
    await t.enterText(find.byKey(const Key('lookup-paste')), ' księżyc ');
    await t.tap(find.byKey(const Key('lookup-keep')));
    await t.pump();

    expect(copied, ['pytanie o lunę']);
    expect(kept, [('lunę', 'księżyc')]);
    expect(find.text('księżyc'), findsOneWidget);
  });
}
