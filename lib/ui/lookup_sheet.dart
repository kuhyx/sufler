import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart' show AnsweredByLabel;
import 'package:sufler/assist/ask.dart';
import 'package:sufler/ui/lookup_text.dart';
import 'package:sufler/ui/manual_explain.dart';

/// sjp.pwn.pl search for [words].
Uri sjpLink(String words) =>
    Uri.parse('https://sjp.pwn.pl/szukaj/${Uri.encodeComponent(words)}.html');

/// Polish Wiktionary entry for [words].
Uri wiktionaryLink(String words) =>
    Uri.parse('https://pl.wiktionary.org/wiki/${Uri.encodeComponent(words)}');

/// A long-pressed word: dictionaries, and "Zapytaj Claude" about the word
/// or its whole sentence ([ask] starts the request, which outlives the
/// sheet).
class LookupSheet extends StatefulWidget {
  /// Creates the sheet for [pick].
  const new({
    required this.pick,
    required this.openLink,
    required this.ask,
    this.prompt,
    this.keep,
    super.key,
  });

  /// The word and its sentence.
  final LookupPick pick;

  /// Opens a web page.
  final Future<void> Function(Uri uri) openLink;

  /// Sends a question about the given words.
  final Ask Function(String selection) ask;

  /// The question to copy where there is no PC to ask (public site); [keep]
  /// then saves the pasted answer, and [ask] is not used.
  final String Function(String selection)? prompt;

  /// Saves a pasted answer about the given words.
  final Future<void> Function(String selection, String answer)? keep;

  @override
  State<LookupSheet> createState() => _LookupSheetState();
}

class _LookupSheetState extends State<LookupSheet> {
  bool _sentence = false;
  Ask? _ask;

  /// The words whose question was copied (manual mode).
  String? _copied;

  String get _words => _sentence ? widget.pick.sentence : widget.pick.word;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ask?.removeListener(_changed);
    super.dispose();
  }

  void _send() => setState(() {
    if (widget.prompt != null) {
      _copied = _words;
    } else {
      _ask = widget.ask(_words)..addListener(_changed);
    }
  });

  Widget _answer(BuildContext context, Ask a) {
    final style = Theme.of(context).textTheme.bodyMedium;
    if (a.answer case final text?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(text, style: style),
          if (a.by case final by?) AnsweredByLabel(by, languageCode: 'pl'),
        ],
      );
    }
    if (a.error case final why?) {
      return Column(
        children: [
          Icon(
            Icons.error_outline,
            semanticLabel: 'Nie udało się: $why',
            size: 28,
          ),
          // What to do, when the phone was asked: an icon cannot say it.
          if (a.fromPhone) Text(why, style: style),
        ],
      );
    }
    if (a.offline) {
      return Row(
        children: [
          const Icon(Icons.cloud_off),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(a.reason ?? offlineAskMessage)),
        ],
      );
    }
    return const Center(child: CircularProgressIndicator());
  }

  @override
  Widget build(BuildContext context) {
    final pick = widget.pick;
    final ask = _ask;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('„$_words”', style: Theme.of(context).textTheme.titleMedium),
            if (pick.sentence != pick.word && ask == null)
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  ChoiceChip(
                    key: const Key('lookup-word'),
                    label: const Icon(
                      Icons.text_fields,
                      semanticLabel: 'słowo',
                    ),
                    selected: !_sentence,
                    onSelected: (_) => setState(() => _sentence = false),
                  ),
                  ChoiceChip(
                    key: const Key('lookup-sentence'),
                    label: const Icon(
                      Icons.format_align_justify,
                      semanticLabel: 'całe zdanie',
                    ),
                    selected: _sentence,
                    onSelected: (_) => setState(() => _sentence = true),
                  ),
                ],
              ),
            ListTile(
              key: const Key('lookup-sjp'),
              leading: const Icon(Icons.menu_book_outlined),
              title: const Icon(
                Icons.menu_book_outlined,
                semanticLabel: 'Słownik',
              ),
              onTap: () => unawaited(widget.openLink(sjpLink(_words))),
            ),
            ListTile(
              key: const Key('lookup-wikislownik'),
              leading: const Icon(Icons.public),
              title: const Icon(Icons.public, semanticLabel: 'Wikisłownik'),
              onTap: () => unawaited(widget.openLink(wiktionaryLink(_words))),
            ),
            if (_copied case final words?)
              ManualExplain(
                key: ValueKey(words),
                prompt: widget.prompt!(words),
                keep: (answer) => widget.keep!(words, answer),
              )
            else if (ask == null)
              FilledButton.icon(
                key: const Key('lookup-claude'),
                onPressed: _send,
                icon: const Icon(
                  Icons.lightbulb_outline,
                  semanticLabel: 'Zapytaj Claude',
                ),
                label: const SizedBox.shrink(),
              )
            else
              _answer(context, ask),
          ],
        ),
      ),
    );
  }
}
