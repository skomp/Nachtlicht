#!/usr/bin/env bash
# Builds the Nachtlicht Extended installer package from a built app.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/build-pkg.sh <app> <version> [--sign <installer identity>] [--out <dir>]

Writes <out>/Nachtlicht-Extended-<version>.pkg (default out: build/) and prints
its path on the last line of stdout. Unsigned without --sign. <version> must be
x.y.z. Exit: 0 ok; 1 failure; 2 usage error.
USAGE
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
esac
if [[ $# -lt 2 ]]; then usage >&2; exit 2; fi
app="$1"; version="$2"; shift 2
sign=""
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root/build"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --sign) [[ $# -ge 2 && -n "$2" ]] || { usage >&2; exit 2; }; sign="$2"; shift 2 ;;
        --out) [[ $# -ge 2 ]] || { usage >&2; exit 2; }; out="$2"; shift 2 ;;
        *) usage >&2; exit 2 ;;
    esac
done

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "error: version must be x.y.z: $version" >&2
    exit 2
fi
if [[ ! -d "$app" ]]; then
    echo "error: no such app bundle: $app" >&2
    exit 2
fi

mkdir -p "$out"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/nachtlicht-pkg.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/scripts" "$tmp/stage" "$tmp/resources" "$tmp/packages"
ditto "$app" "$tmp/stage/$(basename "$app")"
cp "$root/LICENSE" "$tmp/resources/LICENSE"
cp "$root/scripts/pkg/resources/"* "$tmp/resources/"
cp "$root/scripts/pkg/preinstall" "$tmp/scripts/preinstall"
cp "$root/scripts/pkg/postinstall" "$tmp/scripts/postinstall"

pkgbuild --analyze --root "$tmp/stage" "$tmp/components.plist" >/dev/null
i=0
while /usr/libexec/PlistBuddy -c "Print :$i" "$tmp/components.plist" >/dev/null 2>&1; do
    # pkgbuild --analyze omits the key for this app, so Set alone would fail.
    /usr/libexec/PlistBuddy -c "Set :$i:BundleIsRelocatable false" "$tmp/components.plist" 2>/dev/null ||
        /usr/libexec/PlistBuddy -c "Add :$i:BundleIsRelocatable bool false" "$tmp/components.plist"
    i=$((i + 1))
done

pkgbuild --root "$tmp/stage" --component-plist "$tmp/components.plist" \
    --install-location /Applications --scripts "$tmp/scripts" \
    --identifier io.github.skomp.nachtlicht.extended.pkg --version "$version" \
    "$tmp/packages/component.pkg" >/dev/null

cat > "$tmp/Distribution.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Nachtlicht Extended</title>
    <welcome file="welcome.html"/>
    <license file="LICENSE"/>
    <conclusion file="conclusion.html"/>
    <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
    <domains enable_localSystem="true"/>
    <allowed-os-versions>
        <os-version min="26.0"/>
    </allowed-os-versions>
    <choices-outline>
        <line choice="default"/>
    </choices-outline>
    <choice id="default" title="Nachtlicht Extended">
        <pkg-ref id="io.github.skomp.nachtlicht.extended.pkg"/>
    </choice>
    <pkg-ref id="io.github.skomp.nachtlicht.extended.pkg">component.pkg</pkg-ref>
</installer-gui-script>
XML

pkg="$out/Nachtlicht-Extended-$version.pkg"
rm -f "$pkg"
args=(--distribution "$tmp/Distribution.xml" --resources "$tmp/resources" --package-path "$tmp/packages")
if [[ -n "$sign" ]]; then args+=(--sign "$sign" --timestamp); fi
productbuild "${args[@]}" "$pkg" >/dev/null
echo "$pkg"
