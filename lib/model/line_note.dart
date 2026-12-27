import 'package:meta/meta.dart';
import 'package:sufler/model/json.dart';

/// An explanation the assistant gave about part of a line ("Zapytaj
/// Claude"), kept with the line; JSON in DOCS-contract.md "Rehearsal prefs".
@immutable
class LineNote {
  /// Creates a note on [about] (the selected words) saying [text].
  const new({required this.about, required this.text, this.by});

  /// Parses [json] produced by [toJson].
  factory fromJson(Json json) => LineNote(
    about: json['about']! as String,
    text: json['text']! as String,
    by: json['by'] as String?,
  );

  /// The selected word or span the note explains.
  final String about;

  /// The explanation.
  final String text;

  /// Who answered when it was not the PC: `phoneClaude` or `phoneModel`.
  final String? by;

  /// JSON form.
  Json toJson() => {'about': about, 'text': text, 'by': ?by};

  @override
  bool operator ==(Object other) =>
      other is LineNote &&
      other.about == about &&
      other.text == text &&
      other.by == by;

  @override
  int get hashCode => Object.hash(about, text, by);
}
