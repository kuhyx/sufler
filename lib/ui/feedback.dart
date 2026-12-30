import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Text-free snack bars and the delete confirmation (textgate): an icon and
/// a colour on screen; the old sentence stays only as the spoken label.

/// A failure: error glyph on the danger hue; [spoken] is read aloud only.
void showFailure(BuildContext context, String spoken) =>
    showMark(context, _mark(Icons.error_outline, spoken), error: true);

/// A success: check glyph on the neutral bar; [spoken] is read aloud only.
void showDone(BuildContext context, {required String spoken}) =>
    showMark(context, _mark(Icons.check_circle_outline, spoken));

// The row keeps the glyph at the bar's start at its own size.
Widget _mark(IconData icon, String spoken) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [Icon(icon, semanticLabel: spoken)],
);

/// Asks before a delete: keep (focused, also Esc) or a red delete glyph.
Future<bool> confirmDelete(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.delete_forever_outlined),
      actions: [
        TextButton(
          key: const Key('confirm-cancel'),
          autofocus: true,
          onPressed: () => Navigator.of(dialog).pop(false),
          child: const Icon(Icons.close, semanticLabel: 'Anuluj'),
        ),
        FilledButton(
          key: const Key('confirm-delete'),
          style: AppButton.filled(AppButtonTone.danger),
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const Icon(Icons.delete_outline, semanticLabel: 'Usuń'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
