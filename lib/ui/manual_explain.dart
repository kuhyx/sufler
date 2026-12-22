import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// "Zapytaj Claude" without a PC: copy the question, ask it in a chat of your
/// own, paste the answer back; it is saved as a note on the line.
class ManualExplain extends StatefulWidget {
  /// Creates the panel for one [prompt].
  const new({required this.prompt, required this.keep, super.key});

  /// The question to copy.
  final String prompt;

  /// Saves the pasted answer.
  final Future<void> Function(String answer) keep;

  @override
  State<ManualExplain> createState() => _ManualExplainState();
}

class _ManualExplainState extends State<ManualExplain> {
  final _answer = TextEditingController();
  String? _kept;

  @override
  void initState() {
    super.initState();
    _copy();
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  void _copy() =>
      unawaited(Clipboard.setData(ClipboardData(text: widget.prompt)));

  Future<void> _keep() async {
    final text = _answer.text.trim();
    if (text.isEmpty) return;
    await widget.keep(text);
    if (mounted) setState(() => _kept = text);
  }

  @override
  Widget build(BuildContext context) {
    if (_kept case final text?) return Text(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Pytanie skopiowane. Wklej je w swoim czacie z AI, '
          'a odpowiedź wklej tutaj.',
        ),
        TextButton.icon(
          key: const Key('lookup-copy'),
          onPressed: _copy,
          icon: const Icon(Icons.copy),
          label: const Text('Kopiuj ponownie'),
        ),
        TextField(
          key: const Key('lookup-paste'),
          controller: _answer,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(labelText: 'Odpowiedź'),
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton.icon(
          key: const Key('lookup-keep'),
          onPressed: _keep,
          icon: const Icon(Icons.check),
          label: const Text('Zapisz notatkę'),
        ),
        SizedBox(height: MediaQuery.viewInsetsOf(context).bottom),
      ],
    );
  }
}
