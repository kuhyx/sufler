// coverage:ignore-file
// Platform glue: only loads in a browser.
import 'package:http/http.dart' as http;
import 'package:sufler/audio/transcribe_client.dart';
import 'package:sufler/rehearsal/capture.dart';
import 'package:sufler/site_app.dart';
import 'package:sufler/ui/platform/vad_capture.dart';

/// Desktop: the mic through `record`, end of speech by VAD, the text from
/// the voice service (`/api/tts/transcribe`) when it has a recognizer.
SpeechCapture openSpeechCapture() {
  // The public site has no voice service: the VAD alone ends each take.
  if (siteApp) return VadCapture();
  final client = TranscribeClient(client: http.Client(), base: Uri.base);
  return VadCapture(transcribe: client.transcribe);
}

/// The voice service for whole-run takes (a song can be minutes long).
Transcribe? openTranscriber() => siteApp
    ? null
    : TranscribeClient(
        client: http.Client(),
        base: Uri.base,
        timeout: const Duration(minutes: 2),
      ).transcribe;
