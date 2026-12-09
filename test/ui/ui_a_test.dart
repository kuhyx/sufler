// Runs the widget-test files of test/ui in one suite: each suite pays
// ~1 s of start-up (engine, fonts, JIT), so 27 suites cost more than the
// tests. Split in two so `flutter test -j 2` keeps both workers busy.
// Add a new UI test as `<name>_cases.dart` (a `main()`) and list it here.

import 'package:flutter_test/flutter_test.dart';

import 'edit_voice_cases.dart' as edit_voice_case;
import 'flow_cases.dart' as flow_case;
import 'icon_tooltips_cases.dart' as icon_tooltips_case;
import 'library_credit_cases.dart' as library_credit_case;
import 'lookup_cases.dart' as lookup_case;
import 'partner_text_cases.dart' as partner_text_case;
import 'reparse_cache_cases.dart' as reparse_cache_case;
import 'reparse_flow_cases.dart' as reparse_flow_case;
import 'retry_cases.dart' as retry_case;
import 'roles_cases.dart' as roles_case;
import 'sections_fit_cases.dart' as sections_fit_case;
import 'settings_cases.dart' as settings_case;
import 'timing_manual_cases.dart' as timing_manual_case;
import 'tts_speech_cases.dart' as tts_speech_case;

void main() {
  group('edit_voice', edit_voice_case.main);
  group('flow', flow_case.main);
  group('icon_tooltips', icon_tooltips_case.main);
  group('library_credit', library_credit_case.main);
  group('lookup', lookup_case.main);
  group('partner_text', partner_text_case.main);
  group('reparse_cache', reparse_cache_case.main);
  group('reparse_flow', reparse_flow_case.main);
  group('retry', retry_case.main);
  group('roles', roles_case.main);
  group('sections_fit', sections_fit_case.main);
  group('settings', settings_case.main);
  group('timing_manual', timing_manual_case.main);
  group('tts_speech', tts_speech_case.main);
}
