#!/usr/bin/env bash
# Build Nachtlicht as a macOS .app bundle into build/<Name>.app.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/build-app.sh [options]

  --flavour standard|extended  Which app to build (default: standard).
  --sandbox                    Sign with the App Sandbox entitlement.
  --no-sandbox                 Sign without it. Sandbox defaults: standard on,
                               extended off (extended is unsandboxed by design).
  --sign <identity>            Codesign identity (default: ad-hoc, "-"). A real
                               identity also enables the hardened runtime and
                               a secure timestamp.
  --version <x.y.z>            Set CFBundleShortVersionString (default:
                               git describe). CFBundleVersion is always the
                               commit count.
  --install                    Quit a running copy, then copy the app to
                               /Applications.
  -h, --help                   Show this help.

Output: build/Nachtlicht.app or build/Nachtlicht Extended.app. The Extended
app carries the MagSafe LED helper (signed with the same identity) in
Contents/Library/LaunchServices/io.github.skomp.nachtlicht.led-helper; the app
never runs it, build-pkg.sh installs it as an optional root launch daemon.
USAGE
}

flavour=standard
sandbox=""
identity="-"
install=0
release_version=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --flavour)
            [[ $# -ge 2 ]] || { echo "--flavour needs a value" >&2; exit 2; }
            flavour="$2"; shift 2 ;;
        --sandbox) sandbox=1; shift ;;
        --no-sandbox) sandbox=0; shift ;;
        --sign)
            [[ $# -ge 2 ]] || { echo "--sign needs a value" >&2; exit 2; }
            identity="$2"; shift 2 ;;
        --version)
            [[ $# -ge 2 ]] || { echo "--version needs a value" >&2; exit 2; }
            release_version="$2"; shift 2 ;;
        --install) install=1; shift ;;
        -h | --help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [[ -n "$release_version" && ! "$release_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Invalid --version: $release_version (use x.y.z)" >&2
    exit 2
fi

case "$flavour" in
    standard)
        product=Nachtlicht
        executable=Nachtlicht
        app_name="Nachtlicht"
        bundle_id=io.github.skomp.nachtlicht
        default_sandbox=1 ;;
    extended)
        product=NachtlichtExtendedApp
        executable=NachtlichtExtended
        app_name="Nachtlicht Extended"
        bundle_id=io.github.skomp.nachtlicht.extended
        default_sandbox=0 ;;
    *) echo "Unknown flavour: $flavour (use standard or extended)" >&2; exit 2 ;;
esac
sandbox="${sandbox:-$default_sandbox}"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

version="${release_version:-$(git describe --tags --always 2>/dev/null || echo dev)}"
build_number="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

swift build -c release --product "$product"
bin_dir="$(swift build -c release --show-bin-path)"

app="build/$app_name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/$product" "$app/Contents/MacOS/$executable"

sed -e "s|@EXECUTABLE@|$executable|g" \
    -e "s|@BUNDLE_ID@|$bundle_id|g" \
    -e "s|@NAME@|$app_name|g" \
    -e "s|@VERSION@|$version|g" \
    -e "s|@BUILD@|$build_number|g" \
    Resources/Info.plist.template >"$app/Contents/Info.plist"

# The MagSafe LED helper rides inside the Extended app; build-pkg.sh takes it
# from there. Nested code is signed before the app that contains it.
if [[ "$flavour" == extended ]]; then
    swift build -c release --product NachtlichtLEDHelper
    helper_label=io.github.skomp.nachtlicht.led-helper
    mkdir -p "$app/Contents/Library/LaunchServices"
    helper="$app/Contents/Library/LaunchServices/$helper_label"
    cp "$bin_dir/NachtlichtLEDHelper" "$helper"
    helper_args=(--force --sign "$identity" --identifier "$helper_label")
    if [[ "$identity" != "-" ]]; then
        helper_args+=(--options runtime --timestamp)
    fi
    codesign "${helper_args[@]}" "$helper"
fi

sign_args=(--force --sign "$identity")
if [[ "$sandbox" == 1 ]]; then
    sign_args+=(--entitlements Resources/Nachtlicht.entitlements)
else
    # Unsandboxed, but a hardened-runtime app still needs the location entitlement.
    sign_args+=(--entitlements Resources/NachtlichtExtended.entitlements)
fi
# A real identity (not ad-hoc) gets the hardened runtime and a secure
# timestamp, as notarisation requires. This path cannot run without a
# Developer ID certificate; it is first exercised by the owner's signed
# release (release checklist, Task 11).
if [[ "$identity" != "-" ]]; then
    sign_args+=(--options runtime --timestamp)
fi
codesign "${sign_args[@]}" "$app"

echo "Built $app (version $version, sandbox=$sandbox)"

if [[ "$install" == 1 ]]; then
    if pgrep -x "$executable" >/dev/null; then
        osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null 2>&1 || true
        for _ in $(seq 1 20); do
            pgrep -x "$executable" >/dev/null || break
            sleep 0.5
        done
        if pgrep -x "$executable" >/dev/null; then
            echo "Error: $app_name is still running after 10 s; quit it and retry. /Applications was not touched." >&2
            exit 1
        fi
    fi
    rm -rf "/Applications/$app_name.app"
    cp -R "$app" "/Applications/$app_name.app"
    echo "Installed /Applications/$app_name.app"
fi
