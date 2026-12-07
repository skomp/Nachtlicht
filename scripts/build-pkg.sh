#!/usr/bin/env bash
# Builds the installer package for a built Nachtlicht or Nachtlicht Extended app.
# The flavour comes from the app's CFBundleIdentifier.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/build-pkg.sh <app> <version> [--sign <installer identity>] [--out <dir>]

Writes <out>/Nachtlicht-<version>.pkg for the standard app or
<out>/Nachtlicht-Extended-<version>.pkg for the Extended app (default out:
build/) and prints its path on the last line of stdout. Unsigned without --sign. <version> must be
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

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null) || bundle_id=""
case "$bundle_id" in
    io.github.skomp.nachtlicht)
        flavour=standard; app_name="Nachtlicht"; executable=Nachtlicht; file_stem=Nachtlicht ;;
    io.github.skomp.nachtlicht.extended)
        flavour=extended; app_name="Nachtlicht Extended"; executable=NachtlichtExtended; file_stem=Nachtlicht-Extended ;;
    *) echo "error: not a Nachtlicht app (CFBundleIdentifier: ${bundle_id:-none}): $app" >&2; exit 2 ;;
esac
pkg_id="$bundle_id.pkg"

mkdir -p "$out"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/nachtlicht-pkg.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/scripts" "$tmp/stage" "$tmp/resources" "$tmp/packages"
ditto "$app" "$tmp/stage/$(basename "$app")"
cp "$root/LICENSE" "$tmp/resources/LICENSE"
cp "$root/scripts/pkg/resources/$flavour/"* "$tmp/resources/"
# The installer scripts name the Extended app; rewrite the names for the
# standard app. pgrep -x matches whole names, so the two never collide.
for s in preinstall postinstall; do
    sed -e "s/NachtlichtExtended/$executable/g" -e "s/Nachtlicht Extended/$app_name/g" \
        "$root/scripts/pkg/$s" > "$tmp/scripts/$s"
    chmod 755 "$tmp/scripts/$s"
done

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
    --identifier "$pkg_id" --version "$version" \
    "$tmp/packages/component.pkg" >/dev/null

cat > "$tmp/Distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>$app_name</title>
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
    <choice id="default" title="$app_name">
        <pkg-ref id="$pkg_id"/>
    </choice>
    <pkg-ref id="$pkg_id">component.pkg</pkg-ref>
</installer-gui-script>
XML

pkg="$out/$file_stem-$version.pkg"
rm -f "$pkg"
args=(--distribution "$tmp/Distribution.xml" --resources "$tmp/resources" --package-path "$tmp/packages")
if [[ -n "$sign" ]]; then args+=(--sign "$sign" --timestamp); fi
productbuild "${args[@]}" "$pkg" >/dev/null
echo "$pkg"
