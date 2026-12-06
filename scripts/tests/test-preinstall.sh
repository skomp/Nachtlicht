#!/usr/bin/env bash
# Tests scripts/pkg/preinstall using only processes this test starts itself
# (Ruling R1): every non-dry run sets NACHTLICHT_PREINSTALL_PROCESS.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

pre="$root/scripts/pkg/preinstall"
[ -x "$pre" ] || fail "preinstall missing or not executable"
grep -q 'NachtlichtExtended' "$pre" || fail "preinstall does not name NachtlichtExtended"

name="nachtlicht-test-$$"
dir=$(make_temp_home)
pids=""
on_exit 'for p in $pids; do kill -9 "$p" 2>/dev/null || true; done'

export NACHTLICHT_PREINSTALL_PROCESS="$name"
rec="$dir/relaunch-uids"
export NACHTLICHT_RELAUNCH_FILE="$rec"

# 1. dry run, nothing running
out=$(NACHTLICHT_PREINSTALL_DRY_RUN=1 bash "$pre")
assert_eq "nothing running" "$out" "dry run with nothing running"
assert_no_file "$rec"

# 1b. a stale record is removed by a real run with nothing running
echo 4242 >"$rec"
bash "$pre" || fail "preinstall failed with nothing running"
assert_no_file "$rec"

# 2. well-behaved process is stopped
cp /bin/sleep "$dir/$name"
codesign -f -s - "$dir/$name" 2>/dev/null
"$dir/$name" 300 &
pid=$!
pids="$pids $pid"
sleep 0.5
out=$(NACHTLICHT_PREINSTALL_DRY_RUN=1 bash "$pre")
case "$out" in
    "would stop: $name (pids "*"$pid"*")") ;;
    *) fail "dry run output: $out" ;;
esac
kill -0 "$pid" 2>/dev/null || fail "dry run killed the process"
assert_no_file "$rec"

start=$SECONDS
bash "$pre" || fail "preinstall failed on a TERM-able process"
[ $((SECONDS - start)) -le 11 ] || fail "preinstall took too long"
wait "$pid" 2>/dev/null || true
if kill -0 "$pid" 2>/dev/null; then fail "process still running after preinstall"; fi
assert_file "$rec"
assert_eq "$(id -u)" "$(cat "$rec")" "record holds the user who ran it"
rm -f "$rec"

# 3. process that ignores TERM: exit 1 with message after about 10 s
dir2="$dir/ign"
mkdir -p "$dir2"
cp /bin/bash "$dir2/$name"
codesign -f -s - "$dir2/$name" 2>/dev/null
"$dir2/$name" -c 'trap "" TERM; while :; do sleep 1; done' &
pid2=$!
pids="$pids $pid2"
sleep 0.5
rc=0
start=$SECONDS
err=$(bash "$pre" 2>&1 >/dev/null) || rc=$?
elapsed=$((SECONDS - start))
assert_eq "1" "$rc" "exit code for stubborn process"
assert_eq "Nachtlicht Extended is still running. Quit it and run the installer again." "$err" "stderr message"
[ "$elapsed" -ge 9 ] && [ "$elapsed" -le 13 ] || fail "stubborn wait took ${elapsed}s"
kill -9 "$pid2" 2>/dev/null || true
echo "PASS"
