#!/usr/bin/env bash
# Builds ad-hoc apps and checks version stamping, sandbox signing and the
# private-API check. Slow (release builds): runs only with NACHTLICHT_SLOW_TESTS=1.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

if [ "${NACHTLICHT_SLOW_TESTS:-}" != "1" ]; then
    echo "PASS (skipped; set NACHTLICHT_SLOW_TESTS=1)"
    exit 0
fi

cd "$root"
pb=/usr/libexec/PlistBuddy

bash scripts/build-app.sh --flavour standard --version 1.2.3 >/dev/null
plist=build/Nachtlicht.app/Contents/Info.plist
assert_eq "1.2.3" "$($pb -c 'Print CFBundleShortVersionString' "$plist")" "short version"
assert_eq "$(git rev-list --count HEAD)" "$($pb -c 'Print CFBundleVersion' "$plist")" "build number"
assert_eq "io.github.skomp.nachtlicht" "$($pb -c 'Print CFBundleIdentifier' "$plist")" "bundle id"

rc=0
bash scripts/build-app.sh --flavour standard --version 1.2 >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "invalid --version exit code"

ents=$(codesign -d --entitlements - --xml build/Nachtlicht.app 2>/dev/null)
case "$ents" in
    *com.apple.security.app-sandbox*) ;;
    *) fail "standard app lacks app-sandbox entitlement" ;;
esac

bash scripts/check-private-api.sh build/Nachtlicht.app >/dev/null || fail "standard app flagged by private-API check"

bash scripts/build-app.sh --flavour extended >/dev/null
rc=0
out=$(bash scripts/check-private-api.sh "build/Nachtlicht Extended.app" 2>&1) || rc=$?
assert_eq "1" "$rc" "extended app must fail private-API check"
case "$out" in
    *DisplayServices*) ;;
    *) fail "check output does not name DisplayServices: $out" ;;
esac
ents=$(codesign -d --entitlements - --xml "build/Nachtlicht Extended.app" 2>/dev/null)
case "$ents" in
    *com.apple.security.personal-information.location*) ;;
    *) fail "extended app lacks the location entitlement" ;;
esac
case "$ents" in
    *com.apple.security.app-sandbox*) fail "extended app must not be sandboxed" ;;
esac
echo "PASS"
