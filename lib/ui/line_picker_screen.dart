import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/rehearsal/range.dart';
import 'package:sufler/ui/who.dart';

/// How the line picker builds its range.
enum PickMode {
  /// Tap the first and the last line.
  custom,

  /// Choose a start (play start or a section start), tap the last line.
  cumulative,
}

/// Picks a [LineRange] by tapping lines; pops with the range.
class LinePickerScreen extends StatefulWidget {
  /// Creates the picker.
  const new({required this.script, required this.mode, super.key});

  /// Pushes the picker; the chosen range, or null when backed out.
  static Future<LineRange?> pick(
    BuildContext context,
    Script script,
    PickMode mode,
  ) => Navigator.of(context).push(
    MaterialPageRoute<LineRange>(
      builder: (_) => LinePickerScreen(script: script, mode: mode),
    ),
  );

  /// The script.
  final Script script;

  /// Custom from-to or cumulative.
  final PickMode mode;

  @override
  State<LinePickerScreen> createState() => _LinePickerScreenState();
}

class _LinePickerScreenState extends State<LinePickerScreen> {
  int? _first;
  int _from = 0;

  bool get _cumulative => widget.mode == PickMode.cumulative;

  void _tap(int index) {
    if (_cumulative) {
      Navigator.of(context).pop(LineRange.cumulative(from: _from, upTo: index));
    } else if (_first == null) {
      setState(() => _first = index);
    } else {
      Navigator.of(context).pop(LineRange.custom(_first!, index));
    }
  }

  /// What to tap next: a start flag, then an end flag after the line
  /// number already picked; spoken as the old hint.
  Widget get _hint {
    final first = _first;
    final end = first != null || _cumulative;
    return Row(
      spacing: AppSpacing.sm,
      children: [
        if (first != null) ...[
          const Icon(Icons.flag_outlined, size: 20),
          Text('$first'),
          const Icon(Icons.arrow_forward, size: 20),
        ],
        Icon(
          end ? Icons.sports_score : Icons.flag_outlined,
          semanticLabel: _cumulative
              ? 'Stuknij ostatnią kwestię.'
              : first == null
              ? 'Stuknij pierwszą kwestię.'
              : 'Od $first. Stuknij ostatnią kwestię.',
        ),
        const Icon(Icons.touch_app_outlined, size: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.script;
    // One entry per distinct start line (a song may start its scene).
    // Section titles are script content; the very start is a glyph.
    final starts = <int, Widget>{
      0: const Icon(Icons.first_page, semanticLabel: 'Od początku'),
    };
    for (final sec in [...s.scenes, ...s.songs]) {
      starts.putIfAbsent(sec.start, () => Text(sec.title));
    }
    return Scaffold(
      appBar: AppBar(
        title: Icon(
          _cumulative ? Icons.trending_up : Icons.straighten,
          semanticLabel: _cumulative ? 'Narastająco' : 'Własny zakres',
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.all(AppSpacing.md), child: _hint),
          if (_cumulative)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AppMenuField<int>(
                  key: const Key('cumulative-from'),
                  tooltip: 'Od',
                  initialValue: _from,
                  items: [
                    for (final e in starts.entries)
                      DropdownMenuItem(value: e.key, child: e.value),
                  ],
                  onChanged: (v) => setState(() => _from = v ?? 0),
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: s.lines.length,
              itemBuilder: (context, i) {
                final line = s.lines[i];
                final enabled = !_cumulative || i >= _from;
                return ListTile(
                  enabled: enabled,
                  selected: i == _first,
                  leading: Text('$i'),
                  title: Text(
                    line.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: line.isSpoken
                        ? Who(s, [line])
                        : kindGlyph(line.kind, size: 16),
                  ),
                  onTap: enabled ? () => _tap(i) : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
