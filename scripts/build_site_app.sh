#!/bin/bash
# Builds the public browser version into build/site (~/src/utils/site_app).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# The public site signs in nowhere: a fresh checkout gets the empty config, and
# a real one is never compiled in.
if [[ -f lib/assist/firebase_local.dart ]]; then
    mkdir -p build
    cp lib/assist/firebase_local.dart build/firebase_local.keep
    trap 'mv build/firebase_local.keep lib/assist/firebase_local.dart' EXIT
fi
flutter pub get
dart run tool/write_firebase_config.dart --placeholder

flutter build web --release --no-wasm-dry-run --csp --no-web-resources-cdn --no-source-maps \
    --base-href "${SITE_BASE:-/apps/sufler/}" --dart-define=SITE_APP=true \
    -o build/site

# The Anki export writes its database with sqlite3 wasm. The release matches
# the sqlite3 version in pubspec.lock.
version=3.9.3
sha256=e7451780e78c56ff864fe9317a0fbcd6aeb2e8de3beba7f5efd963202f7ec3d9
wasm=build/sqlite3-$version.wasm
if [[ ! -f $wasm ]]; then
    curl -sfL -o "$wasm" \
        "https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-$version/sqlite3.wasm"
fi
echo "$sha256  $wasm" | sha256sum -c --quiet
cp "$wasm" build/site/sqlite3.wasm

# Only the public build is rewritten, so the desktop app keeps its window name.
sed -i \
    -e 's|<title>sufler</title>|<title>Sufler: nauka roli na pamięć</title>|' \
    -e 's|<html>|<html lang="pl">|' \
    -e 's|content="Learn your lines:[^"]*"|content="Nauka roli na pamięć: kwestie partnerów czytane na głos, pauza na twoją, fiszki do Anki. Wszystko zostaje w przeglądarce."|' \
    build/site/index.html
sed -i 's|"name": "Sufler"|"name": "Sufler: nauka roli na pamięć"|' build/site/manifest.json

find build/site -name '*.map' -delete
