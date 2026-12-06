#!/usr/bin/env bash
# notarize.sh argument and environment validation only; never reaches xcrun.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

n="$root/scripts/notarize.sh"
dir=$(make_temp_home)
touch "$dir/x.pkg"

rc=0
err=$(env -u NOTARY_KEY_PATH -u NOTARY_KEY_ID -u NOTARY_ISSUER_ID bash "$n" "$dir/x.pkg" 2>&1 >/dev/null) || rc=$?
assert_eq "2" "$rc" "exit code with no credentials"
for v in NOTARY_KEY_PATH NOTARY_KEY_ID NOTARY_ISSUER_ID; do
    case "$err" in *"$v"*) ;; *) fail "stderr does not name $v: $err" ;; esac
done

rc=0
err=$(env -u NOTARY_KEY_ID NOTARY_KEY_PATH=a NOTARY_ISSUER_ID=c bash "$n" "$dir/x.pkg" 2>&1 >/dev/null) || rc=$?
assert_eq "2" "$rc" "exit code with one missing"
case "$err" in *NOTARY_KEY_ID*) ;; *) fail "missing var not named: $err" ;; esac
case "$err" in *NOTARY_KEY_PATH*|*NOTARY_ISSUER_ID*) fail "present var wrongly named: $err" ;; esac

rc=0
NOTARY_KEY_PATH=a NOTARY_KEY_ID=b NOTARY_ISSUER_ID=c bash "$n" "$dir/missing.pkg" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "missing pkg"

rc=0
bash "$n" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "no arguments"
echo "PASS"
