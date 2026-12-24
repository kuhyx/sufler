#!/bin/bash
# The nightly checks on kuhy's PC (todoImplementer nightly.py). Every check runs,
# also after a red one; the red ones are named at the end.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

red=()
check() { # check <name> <command...>; exit 75 means the build queue is busy
    local name=$1 rc
    shift
    echo "== $name"
    while :; do
        rc=0
        "$@" || rc=$?
        ((rc == 75)) || break
    done
    ((rc == 0)) || red+=("$name")
}

check firebase-config fvm dart run tool/write_firebase_config.dart --placeholder
check format fvm dart format --output=none --set-exit-if-changed lib bin test
check tests fvm flutter test --reporter=compact -j 4
check md-naming bash "$HOME/src/utils/scripts/check_md_naming.sh" --all

if ((${#red[@]})); then
    echo "nightly: red: ${red[*]}" >&2
    exit 1
fi
echo "nightly: all green"
