#!/usr/bin/env bash
# Tests scripts/pkg/postinstall. Never starts an app: every run is a dry run,
# except one real run whose app path does not exist.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

post="$root/scripts/pkg/postinstall"
[ -x "$post" ] || fail "postinstall missing or not executable"
grep -q '/Applications/Nachtlicht Extended.app' "$post" || fail "postinstall does not name the app"

dir=$(make_temp_home)
rec="$dir/relaunch-uids"
export NACHTLICHT_RELAUNCH_FILE="$rec"
app="/Applications/Nachtlicht Extended.app"
me=$(id -u)
user=$(id -un)

# 1. no record
out=$(NACHTLICHT_POSTINSTALL_DRY_RUN=1 bash "$post")
assert_eq "nothing to relaunch" "$out" "dry run without a record"

# 2. own uid, a duplicate, root and junk: one line, for the own user only
printf '%s\n%s\n0\njunk\n\n' "$me" "$me" >"$rec"
out=$(NACHTLICHT_POSTINSTALL_DRY_RUN=1 bash "$post" /pkg "/Applications" "/" "/")
assert_eq "would relaunch: $app for $user (uid $me)" "$out" "dry run with a record"
assert_file "$rec"

# 3. empty record
: >"$rec"
out=$(NACHTLICHT_POSTINSTALL_DRY_RUN=1 bash "$post")
assert_eq "nothing to relaunch" "$out" "dry run with an empty record"

# 4. install to another volume
echo "$me" >"$rec"
out=$(NACHTLICHT_POSTINSTALL_DRY_RUN=1 bash "$post" /pkg "/Volumes/Other/Applications" "/Volumes/Other" "/Volumes/Other")
assert_eq "nothing to relaunch" "$out" "dry run for another volume"

# 5. real run, app missing: exit 0, nothing started, record consumed
rc=0
NACHTLICHT_POSTINSTALL_APP="$dir/Missing.app" bash "$post" >/dev/null 2>&1 || rc=$?
assert_eq "0" "$rc" "exit code with the app missing"
assert_no_file "$rec"

echo "PASS"
