#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"
script="$here/../migrate-config.sh"

tail_path="Library/Application Support/Nachtlicht"
setup() {
    HOME=$(make_temp_home)
    export HOME
    OLD="$HOME/Library/Containers/local.nachtlicht.app/Data/$tail_path"
    NEWC="$HOME/Library/Containers/io.github.skomp.nachtlicht"
    NEW="$NEWC/Data/$tail_path"
}
run() { # run <args...>: sets OUT, ERR, RC
    local o e
    o=$(mktemp "$HOME/out.XXXXXX"); e=$(mktemp "$HOME/err.XXXXXX")
    RC=0
    bash "$script" "$@" >"$o" 2>"$e" || RC=$?
    OUT=$(cat "$o"); ERR=$(cat "$e")
}
contains() { case "$2" in *"$1"*) ;; *) fail "$3: missing '$1' in '$2'" ;; esac; }
make_old() { mkdir -p "$OLD"; printf '{"a":1}\n' >"$OLD/config.json"; }

# (a) old config, no new container
setup; make_old
run
assert_eq 1 "$RC" "(a) exit"
contains "Launch the new Nachtlicht once" "$ERR" "(a) stderr"
assert_no_file "$NEWC"

# (b) old config, new container Data dir, no new config
setup; make_old; mkdir -p "$NEWC/Data"
run
assert_eq 0 "$RC" "(b) exit"
assert_file "$NEW/config.json"
cmp -s "$OLD/config.json" "$NEW/config.json" || fail "(b) not byte-identical"
contains "Copied" "$OUT" "(b) stdout"

# (c) new config exists
setup; make_old; mkdir -p "$NEW"; printf 'keep\n' >"$NEW/config.json"
run
assert_eq 0 "$RC" "(c) exit"
assert_eq "keep" "$(cat "$NEW/config.json")" "(c) unchanged"
contains "already exists" "$OUT" "(c) stdout"

# (d) no old config
setup
run
assert_eq 0 "$RC" "(d) exit"
contains "Nothing to migrate" "$OUT" "(d) stdout"

# (e) dry run
setup; make_old; mkdir -p "$NEWC/Data"
run --dry-run
assert_eq 0 "$RC" "(e) exit"
assert_no_file "$NEW/config.json"
contains "Would copy" "$OUT" "(e) stdout"

# usage errors
setup
run --bogus
assert_eq 2 "$RC" "bogus flag exit"
run -h
assert_eq 0 "$RC" "help exit"
