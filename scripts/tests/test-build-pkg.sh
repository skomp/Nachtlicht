#!/usr/bin/env bash
# Builds the Extended app and installer pkg (unsigned) and inspects it with
# pkgutil (read-only). Slow: runs only with NACHTLICHT_SLOW_TESTS=1.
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
bash scripts/build-app.sh --flavour extended --version 0.0.1 >/dev/null
out=$(cd "$(make_temp_home)" && pwd -P)
pkg=$(bash scripts/build-pkg.sh "build/Nachtlicht Extended.app" 0.0.1 --out "$out" | tail -n 1)
assert_eq "$out/Nachtlicht-Extended-0.0.1.pkg" "$pkg" "printed pkg path"
assert_file "$pkg"

rc=0
bash scripts/build-pkg.sh "build/Nachtlicht Extended.app" 1.0 --out "$out" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "invalid version"

rc=0
bash scripts/build-pkg.sh "build/Nachtlicht Extended.app" 0.0.1 --sign "" --out "$out" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "empty --sign is a usage error"

x="$out/expanded"
pkgutil --expand "$pkg" "$x"
dist="$x/Distribution"
assert_file "$dist"
grep -q 'hostArchitectures="arm64"' "$dist" || fail "Distribution lacks hostArchitectures"
grep -q 'os-version min="26.0"' "$dist" || fail "Distribution lacks os-version min"

comp=$(find "$x" -maxdepth 1 -name '*.pkg' -type d | head -n 1)
[ -n "$comp" ] || fail "no component package in expansion"
info="$comp/PackageInfo"
assert_file "$info"
grep -q 'install-location="/Applications"' "$info" || fail "install-location not /Applications"
grep -q 'identifier="io.github.skomp.nachtlicht.extended.pkg"' "$info" || fail "pkg identifier"
# Measured: pkgutil yields relocatable="false" on <pkg-info> and an empty <relocate/> (no <bundle> children).
grep -q 'relocatable="false"' "$info" || fail "pkg-info not relocatable=false"
if grep -q '<relocate>' "$info"; then fail "<relocate> lists bundles"; fi
[ -x "$comp/Scripts/preinstall" ] || fail "Scripts/preinstall not executable"
[ -x "$comp/Scripts/postinstall" ] || fail "Scripts/postinstall not executable"

files=$(pkgutil --payload-files "$pkg")
printf '%s\n' "$files" | grep -qxF './Nachtlicht Extended.app/Contents/MacOS/NachtlichtExtended' \
    || fail "payload lacks the executable"
if [ -e "$comp/Scripts/resources" ] || [ -e "$comp/Scripts/welcome.html" ]; then fail "HTML resources shipped in Scripts"; fi
echo "PASS"
