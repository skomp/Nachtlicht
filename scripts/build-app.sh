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
  --sign <identity>            Codesign identity (default: ad-hoc, "-").
  --install                    Quit a running copy, then copy the app to
                               /Applications.
  -h, --help                   Show this help.

Output: build/Nachtlicht.app or build/Nachtlicht Extended.app
USAGE
}

flavour=standard
sandbox=""
identity="-"
install=0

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
        --install) install=1; shift ;;
        -h | --help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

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

version="$(git describe --tags --always 2>/dev/null || echo dev)"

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
    Resources/Info.plist.template >"$app/Contents/Info.plist"

sign_args=(--force --sign "$identity")
if [[ "$sandbox" == 1 ]]; then
    sign_args+=(--entitlements Resources/Nachtlicht.entitlements)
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
