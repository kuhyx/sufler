// Runs the widget-test files of test/ui in one suite: each suite pays
// ~1 s of start-up (engine, fonts, JIT), so 27 suites cost more than the
// tests. Split in two so `flutter test -j 2` keeps both workers busy.
// Add a new UI test as `<name>_cases.dart` (a `main()`) and list it here.

import 'package:flutter_test/flutter_test.dart';

import 'correction_cases.dart' as correction_case;
import 'learn_cases.dart' as learn_case;
import 'library_fit_cases.dart' as library_fit_case;
import 'options_fit_cases.dart' as options_fit_case;
import 'pc_session_tile_cases.dart' as pc_session_tile_case;
import 'picker_cases.dart' as picker_case;
import 'rehearsal_cases.dart' as rehearsal_case;
import 'tabs_record_cases.dart' as tabs_record_case;
import 'text_free_cases.dart' as text_free_case;
import 'timing_cases.dart' as timing_case;
import 'timing_estimate_cases.dart' as timing_estimate_case;
import 'tools_cases.dart' as tools_case;
import 'whole_runs_cases.dart' as whole_runs_case;

void main() {
  group('correction', correction_case.main);
  group('learn', learn_case.main);
  group('library_fit', library_fit_case.main);
  group('options_fit', options_fit_case.main);
  group('pc_session_tile', pc_session_tile_case.main);
  group('picker', picker_case.main);
  group('rehearsal', rehearsal_case.main);
  group('tabs_record', tabs_record_case.main);
  group('text_free', text_free_case.main);
  group('timing', timing_case.main);
  group('timing_estimate', timing_estimate_case.main);
  group('tools', tools_case.main);
  group('whole_runs', whole_runs_case.main);
}
