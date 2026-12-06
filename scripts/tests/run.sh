#!/usr/bin/env bash
# Runs every scripts/tests/test-*.sh and prints PASS/FAIL per test.
set -euo pipefail

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    echo "usage: run.sh   Run every scripts/tests/test-*.sh; exit 1 if any fail."
    exit 0
fi
if [ "$#" -gt 0 ]; then
    echo "usage: run.sh" >&2
    exit 2
fi

dir=$(cd "$(dirname "$0")" && pwd)
failed=0
for t in "$dir"/test-*.sh; do
    [ -e "$t" ] || continue
    name=$(basename "$t" .sh)
    if out=$(bash "$t" 2>&1); then
        echo "PASS $name"
    else
        echo "FAIL $name"
        printf '%s\n' "$out" | sed 's/^/    /'
        failed=1
    fi
done
exit "$failed"
