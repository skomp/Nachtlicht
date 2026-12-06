#!/usr/bin/env bash
# Fails if an app's executable contains private-API strings.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/check-private-api.sh <path/to/App.app>

Runs strings on Contents/MacOS/<CFBundleExecutable> and looks for
DisplayServices and IOHIDEventSystemClient.
Exit 0 if none found, 1 if found, 2 on usage errors.
USAGE
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
esac
if [[ $# -ne 1 ]]; then usage >&2; exit 2; fi

app="$1"
plist="$app/Contents/Info.plist"
[[ -f "$plist" ]] || { echo "Not an app bundle: $app" >&2; exit 2; }
name="$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$plist")"
exe="$app/Contents/MacOS/$name"
[[ -f "$exe" ]] || { echo "Missing executable: $exe" >&2; exit 2; }

all="$(strings -a "$exe")"
found=0
for s in DisplayServices IOHIDEventSystemClient; do
    if grep -q "$s" <<<"$all"; then
        echo "FOUND private API string '$s' in $exe" >&2
        found=1
    fi
done
if [[ "$found" == 1 ]]; then
    exit 1
fi
echo "OK: no private API strings in $exe"
