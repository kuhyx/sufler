import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/ui/who.dart';

/// Result of [LineEditDialog].
typedef LineEdit = ({List<String> speakers, LineKind kind});

/// Result of [MergeDialog]: character [from] is really [into].
typedef MergePick = ({String from, String into});

/// Change one line's speakers and kind.
class LineEditDialog extends StatefulWidget {
  /// Creates the dialog.
  const new({required this.script, required this.line, super.key});

  /// The script (cast list).
  final Script script;

  /// The line being edited.
  final ScriptLine line;

  @override
  State<LineEditDialog> createState() => _LineEditDialogState();
}

class _LineEditDialogState extends State<LineEditDialog> {
  late List<String> _speakers = [...widget.line.speakers];
  late LineKind _kind = widget.line.kind;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Icon(
      Icons.edit_document,
      semanticLabel: 'Kwestia ${widget.line.index}',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.line.text),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: AppMenuField<LineKind>(
              key: const Key('kind'),
              tooltip: 'Rodzaj',
              initialValue: _kind,
              items: [
                for (final k in LineKind.values)
                  DropdownMenuItem(value: k, child: kindGlyph(k)),
              ],
              onChanged: (k) => setState(() => _kind = k ?? _kind),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const Icon(Icons.person, semanticLabel: 'Mówią'),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final c in widget.script.characters)
                FilterChip(
                  label: Text(c.name),
                  selected: _speakers.contains(c.id),
                  onSelected: (on) => setState(
                    () => _speakers = on
                        ? [..._speakers, c.id]
                        : (_speakers.where((id) => id != c.id).toList()),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      IconButton(
        key: const Key('line-cancel'),
        icon: const Icon(Icons.close, semanticLabel: 'Anuluj'),
        onPressed: () => Navigator.of(context).pop(),
      ),
      IconButton(
        key: const Key('line-save'),
        icon: const Icon(Icons.check, semanticLabel: 'Zapisz'),
        onPressed: () =>
            Navigator.of(context)
                .pop<LineEdit>((speakers: _speakers, kind: _kind)),
      ),
    ],
  );
}

/// Pick two characters to merge (alias A -> B).
class MergeDialog extends StatefulWidget {
  /// Creates the dialog.
  const new({required this.script, super.key});

  /// The script (cast list).
  final Script script;

  @override
  State<MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<MergeDialog> {
  late String _from = widget.script.characters.last.id;
  late String _into = widget.script.characters.first.id;

  Widget _pick(Key key, String value, ValueChanged<String> on) => Align(
    alignment: Alignment.centerLeft,
    child: AppMenuField<String>(
      key: key,
      tooltip: 'Postać',
      initialValue: value,
      items: [
        for (final c in widget.script.characters)
          DropdownMenuItem(value: c.id, child: Text(c.name)),
      ],
      onChanged: (v) => setState(() => on(v ?? value)),
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Icon(Icons.merge, semanticLabel: 'Scal postacie'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.person_outline,
          semanticLabel: 'Postać (np. literówka)',
        ),
        _pick(const Key('merge-from'), _from, (v) => _from = v),
        const SizedBox(height: AppSpacing.xs),
        _pick(const Key('merge-into'), _into, (v) => _into = v),
      ],
    ),
    actions: [
      IconButton(
        key: const Key('merge-cancel'),
        icon: const Icon(Icons.close, semanticLabel: 'Anuluj'),
        onPressed: () => Navigator.of(context).pop(),
      ),
      IconButton(
        key: const Key('merge-save'),
        icon: const Icon(Icons.merge, semanticLabel: 'Scal'),
        onPressed: _from == _into
            ? null
            : () =>
                  Navigator.of(context)
                      .pop<MergePick>((from: _from, into: _into)),
      ),
    ],
  );
}
