## Commands

- run: `flutter run`
- test: `flutter test -j 4 --reporter=compact`
- nightly: `scripts/nightly.sh`
- test-changed: `scripts/test_changed.sh`
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: n/a: dropped (kuhy, 2026-11-27)
- coverage-gaps: n/a: dropped (kuhy, 2026-11-27)
- build-apk: `scripts/build_apk.sh prep`, then `dart`, `kotlin`, `assemble` (one call each)
- deploy: `scripts/deploy.sh`

`-j 4`: each widget-test process (test/ui) peaks ~300 MB; default -j (=cores)
exceeds the 2 GiB `capped.sh` ceiling and a flutter_tester is OOM-killed
("Cannot add event while adding stream"). The nightly run has 8 GB and uses `-j 4`.

UI widget tests: `test/ui/*_cases.dart` (each a `main()`) are run by two
aggregators, `test/ui/ui_a_test.dart` and `ui_b_test.dart` (one suite each:
a suite start costs ~1 s, 27 of them took the suite from ~29 s to ~58 s under
`-j 2`, over the 60 s build-slot cap). A new UI test goes in as
`<name>_cases.dart` and is listed in one aggregator; run one with
`flutter test test/ui/ui_a_test.dart --plain-name <group>`.

`deploy` pulls ~/src/sufler (the TTS unit runs from it), installs the desktop
package, restarts `sufler-tts` and puts the release APK on kuhy's app store,
from where the phone installs it on its own; `--health` runs just the checks.

Build with `scripts/build_apk.sh` or `deploy`, not with a one-shot `flutter build
apk --release`: they work in warm-daemon stages (prep 5 s, dart 8-46 s, kotlin
6 s, assemble ~37 s), one stage per call, so a loaded PC stays under the 60 s cap
too. A one-shot holds a build slot 36-43 s (78 s until 2026-12-25). Two things in
`android/` keep it short: `flutter_worker.gradle` compiles the Dart code beside
the rest and stops the plugins from packing AARs that no one uses, and
`app/build.gradle.kts` turns release lint off (it only advised; an empty
`lintVitalRelease` stays, since the staged build excludes it by name).

## Project rules

- Never commit a real script (PDF/DOCX/ODT) or text extracted from one: plays are
  copyrighted and this repo is public. Integration tests read a local path from
  `SUFLER_SCRIPT_PDF`; in-repo fixtures are synthetic.
- `lib/model/` + `DOCS-contract*.md` are the contract between importers,
  rehearsal, TTS and Anki export. Change both together.
- `lib/assist/firebase_local.dart` is generated and gitignored: run
  `dart run tool/write_firebase_config.dart` once per checkout (`--placeholder`
  without `~/.config/crdt-sync/`), or nothing compiles. Never commit it.
- Desktop = web build in Chrome via a loopback wrapper (see the
  `flutter-desktop-to-chrome` skill); there is deliberately no `linux/` target.
