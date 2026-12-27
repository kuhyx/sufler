/// Why the PC could not answer an [explain] (shown to the actor as is).
///
/// `renderLine` never throws it: a clip it cannot get is just null.
library;

/// An explanation the PC could not give.
class AssistantError implements Exception {
  /// Creates the error.
  const new(this.message);

  /// Polish text for the actor (may carry the service's own reason).
  final String message;

  @override
  String toString() => message; // the UI shows '$e' as is
}

/// The PC will not answer this question: it never ran it, or it failed. It
/// is safe to ask somewhere else.
class PcUnavailable extends AssistantError {
  /// Creates the error.
  const new(super.message, {this.answered = false});

  /// Whether the PC itself replied with this error (not just silent).
  final bool answered;
}

/// The PC took the question and its answer is gone: never run it again.
class PcAnswerLost extends AssistantError {
  /// Creates the error.
  const new()
    : super('PC wziął to pytanie, ale odpowiedź przepadła — zapytaj ponownie.');
}

/// The PC may be running (or have run) the question: asking elsewhere could
/// run it twice. Wait for that same request.
class PcMayHaveRun extends AssistantError {
  /// Creates the error.
  const new(super.message);
}

/// The phone could not answer either.
class PhoneFailed extends AssistantError {
  /// Creates the error.
  const new(super.message, {this.mayStillRun = false, this.pcRefused = false});

  /// Whether the PC had already refused this question with its own error.
  final bool pcRefused;

  /// Whether the phone may still be working on it.
  final bool mayStillRun;
}
