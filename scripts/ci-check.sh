#!/usr/bin/env bash
# The single quality gate; both GitHub workflows call it. Stops at the first failure.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/ci-check.sh

Runs: swift --version; swift build (warnings as errors); swift test;
scripts/tests/run.sh; ad-hoc builds of both flavours; private-API check
of the standard app. Exit 0 on success, non-zero at the first failure.
USAGE
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
esac
if [[ $# -gt 0 ]]; then usage >&2; exit 2; fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
export NACHTLICHT_SLOW_TESTS=1

step() { echo "==> $*"; }

step "swift --version"
swift --version
step "swift build"
swift build --build-tests -Xswiftc -warnings-as-errors
step "swift test"
swift test
step "script tests"
bash scripts/tests/run.sh
step "build standard"
bash scripts/build-app.sh --flavour standard
step "build extended"
bash scripts/build-app.sh --flavour extended
step "private-API check"
bash scripts/check-private-api.sh "build/Nachtlicht.app"
