#!/usr/bin/env bash
# Builds both apps and their installer pkgs (unsigned) and inspects it with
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
bash scripts/build-app.sh --flavour standard --version 0.0.1 >/dev/null
bash scripts/build-app.sh --flavour extended --version 0.0.1 >/dev/null
out=$(cd "$(make_temp_home)" && pwd -P)

rc=0
bash scripts/build-pkg.sh "build/Nachtlicht Extended.app" 1.0 --out "$out" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "invalid version"

rc=0
bash scripts/build-pkg.sh "build/Nachtlicht Extended.app" 0.0.1 --sign "" --out "$out" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "empty --sign is a usage error"

rc=0
mkdir -p "$out/Other.app/Contents"
bash scripts/build-pkg.sh "$out/Other.app" 0.0.1 --out "$out" >/dev/null 2>&1 || rc=$?
assert_eq "2" "$rc" "an app that is not Nachtlicht is a usage error"

# check_pkg <app> <pkg file name> <pkg identifier> <app name> <executable> <welcome text>
check_pkg() {
    local app="$1" file="$2" id="$3" name="$4" exe="$5" welcome="$6"
    local pkg x dist comp info files
    pkg=$(bash scripts/build-pkg.sh "$app" 0.0.1 --out "$out" | tail -n 1)
    assert_eq "$out/$file" "$pkg" "printed pkg path ($name)"
    assert_file "$pkg"

    x="$out/expanded-$exe"
    pkgutil --expand "$pkg" "$x"
    dist="$x/Distribution"
    assert_file "$dist"
    grep -q 'hostArchitectures="arm64"' "$dist" || fail "Distribution lacks hostArchitectures ($name)"
    grep -q 'os-version min="26.0"' "$dist" || fail "Distribution lacks os-version min ($name)"
    grep -qF "<title>$name</title>" "$dist" || fail "Distribution title is not $name"
    grep -qF "<pkg-ref id=\"$id\"" "$dist" || fail "Distribution pkg-ref is not $id"
    grep -qF "$welcome" "$x/Resources/welcome.html" || fail "welcome.html is not the $name text"

    comp="$x/component.pkg"
    [ -d "$comp" ] || fail "no app component package in expansion ($name)"
    info="$comp/PackageInfo"
    assert_file "$info"
    grep -q 'install-location="/Applications"' "$info" || fail "install-location not /Applications ($name)"
    grep -q "identifier=\"$id\"" "$info" || fail "pkg identifier ($name)"
    # Measured: pkgutil yields relocatable="false" on <pkg-info> and an empty <relocate/> (no <bundle> children).
    grep -q 'relocatable="false"' "$info" || fail "pkg-info not relocatable=false ($name)"
    if grep -q '<relocate>' "$info"; then fail "<relocate> lists bundles ($name)"; fi
    [ -x "$comp/Scripts/preinstall" ] || fail "Scripts/preinstall not executable ($name)"
    [ -x "$comp/Scripts/postinstall" ] || fail "Scripts/postinstall not executable ($name)"
    grep -qF "name=\"\${NACHTLICHT_PREINSTALL_PROCESS:-$exe}\"" "$comp/Scripts/preinstall" \
        || fail "preinstall does not stop $exe"
    grep -qF "/Applications/$name.app}" "$comp/Scripts/postinstall" \
        || fail "postinstall does not relaunch $name"

    files=$(pkgutil --payload-files "$pkg")
    printf '%s\n' "$files" | grep -qxF "./$name.app/Contents/MacOS/$exe" \
        || fail "payload lacks the executable ($name)"
    if [ -e "$comp/Scripts/resources" ] || [ -e "$comp/Scripts/welcome.html" ]; then fail "HTML resources shipped in Scripts ($name)"; fi
}

check_pkg "build/Nachtlicht Extended.app" "Nachtlicht-Extended-0.0.1.pkg" \
    io.github.skomp.nachtlicht.extended.pkg "Nachtlicht Extended" NachtlichtExtended \
    "uses private macOS interfaces"
check_pkg "build/Nachtlicht.app" "Nachtlicht-0.0.1.pkg" \
    io.github.skomp.nachtlicht.pkg "Nachtlicht" Nachtlicht \
    "only public macOS interfaces"

# The MagSafe LED helper: inside the Extended app, an optional choice of the
# Extended pkg that is off by default, and absent from the standard app and pkg.
label=io.github.skomp.nachtlicht.led-helper
helper_id=io.github.skomp.nachtlicht.extended.led-helper.pkg
embedded="build/Nachtlicht Extended.app/Contents/Library/LaunchServices/$label"
[ -x "$embedded" ] || fail "Extended app lacks the helper"
ident=$(codesign -dv "$embedded" 2>&1 | sed -n 's/^Identifier=//p')
assert_eq "$label" "$ident" "helper code-signing identifier"
[ ! -e "build/Nachtlicht.app/Contents/Library/LaunchServices" ] || fail "standard app carries the helper"

dist="$out/expanded-NachtlichtExtended/Distribution"
grep -q 'customize="always"' "$dist" || fail "Extended pkg must show the component checklist as its own step"
choice=$(grep -F '<choice id="led-helper"' "$dist") || fail "no led-helper choice"
case "$choice" in *'title="MagSafe LED control"'*) ;; *) fail "helper choice title: $choice" ;; esac
case "$choice" in *'start_selected="false"'*) ;; *) fail "helper choice not off by default: $choice" ;; esac
case "$choice" in
    *'description="Turns the MagSafe LED off at night while charging continues. Installs a small helper that runs as root."'*) ;;
    *) fail "helper choice description: $choice" ;;
esac
app_choice=$(grep -F '<choice id="default"' "$dist")
case "$app_choice" in *'enabled="false"'*'selected="true"'*) ;; *) fail "app choice is not required: $app_choice" ;; esac
grep -qF "<pkg-ref id=\"$helper_id\"" "$dist" || fail "Distribution lacks the helper pkg-ref"

hcomp="$out/expanded-NachtlichtExtended/led-helper.pkg"
[ -d "$hcomp" ] || fail "no helper component package"
grep -q 'install-location="/"' "$hcomp/PackageInfo" || fail "helper install-location not /"
grep -q "identifier=\"$helper_id\"" "$hcomp/PackageInfo" || fail "helper pkg identifier"
[ -x "$hcomp/Scripts/preinstall" ] || fail "helper preinstall not executable"
[ -x "$hcomp/Scripts/postinstall" ] || fail "helper postinstall not executable"
grep -qF 'launchctl bootout "system/$label"' "$hcomp/Scripts/preinstall" || fail "helper preinstall does not boot out"
grep -qF 'launchctl bootstrap system "$plist"' "$hcomp/Scripts/postinstall" || fail "helper postinstall does not bootstrap"
# mode uid gid per path, from the component's bill of materials.
bom=$(lsbom -p fMUG "$hcomp/Bom")
printf '%s\n' "$bom" | grep -qE "^\./Library/PrivilegedHelperTools/$label[[:space:]]+-rwxr-xr-x[[:space:]]+root[[:space:]]+wheel$" \
    || fail "helper binary not root:wheel 755: $bom"
printf '%s\n' "$bom" | grep -qE "^\./Library/LaunchDaemons/$label\.plist[[:space:]]+-rw-r--r--[[:space:]]+root[[:space:]]+wheel$" \
    || fail "daemon plist not root:wheel 644: $bom"

sdist="$out/expanded-Nachtlicht/Distribution"
grep -q 'customize="never"' "$sdist" || fail "standard pkg must not offer Customize"
if grep -q 'led-helper' "$sdist"; then fail "standard pkg mentions the helper"; fi
grep -qF '<choice id="default" title="Nachtlicht">' "$sdist" || fail "standard app choice changed"
[ ! -e "$out/expanded-Nachtlicht/led-helper.pkg" ] || fail "standard pkg has a helper component"
if pkgutil --payload-files "$out/Nachtlicht-0.0.1.pkg" | grep -q PrivilegedHelperTools; then
    fail "standard pkg installs a helper"
fi
echo "PASS"
