#!/usr/bin/env bash
# Shared helpers for scripts/tests/test-*.sh. Source this file.
# Works under macOS stock bash 3.2.

# make_temp_home runs in a command substitution (a subshell), so it cannot
# register directories itself. All of them live under one root created here
# at source time, and that root is removed on EXIT of the sourcing script.
_LIB_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/nachtlicht-test.XXXXXX")
trap 'rm -rf "$_LIB_ROOT"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# assert_eq <expected> <actual> <msg>
assert_eq() {
    if [ "$1" != "$2" ]; then
        fail "$3 (expected '$1', got '$2')"
    fi
}

assert_file() {
    [ -f "$1" ] || fail "expected file: $1"
}

assert_no_file() {
    [ ! -e "$1" ] || fail "unexpected file: $1"
}

# Prints a fresh directory; removed on EXIT.
make_temp_home() {
    mktemp -d "$_LIB_ROOT/home.XXXXXX"
}
