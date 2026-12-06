#!/usr/bin/env bash
# Submits a pkg to Apple notarization, staples it and checks Gatekeeper.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/notarize.sh <pkg>

Environment (all required):
  NOTARY_KEY_PATH    path to the App Store Connect API key (.p8)
  NOTARY_KEY_ID      API key id
  NOTARY_ISSUER_ID   API issuer id

Submits with notarytool --wait, staples, then runs spctl --assess.
Exit: 0 accepted; 1 failure; 2 usage error.
USAGE
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
esac
if [[ $# -ne 1 ]]; then usage >&2; exit 2; fi
pkg="$1"

missing=0
for v in NOTARY_KEY_PATH NOTARY_KEY_ID NOTARY_ISSUER_ID; do
    if [[ -z "${!v:-}" ]]; then
        echo "error: $v is not set" >&2
        missing=1
    fi
done
if [[ $missing -ne 0 ]]; then exit 2; fi
if [[ ! -f "$pkg" ]]; then
    echo "error: no such file: $pkg" >&2
    exit 2
fi

result=$(xcrun notarytool submit "$pkg" \
    --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" \
    --wait --output-format json) || {
    echo "error: notarytool submit failed" >&2
    printf '%s\n' "$result" >&2
    exit 1
}
status=$(printf '%s' "$result" | plutil -extract status raw -o - - 2>/dev/null || echo "unknown")
id=$(printf '%s' "$result" | plutil -extract id raw -o - - 2>/dev/null || echo "")

if [[ "$status" != "Accepted" ]]; then
    echo "error: notarization status: $status" >&2
    if [[ -n "$id" ]]; then
        xcrun notarytool log "$id" \
            --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" >&2 || true
    fi
    exit 1
fi

xcrun stapler staple "$pkg"
assessment=$(spctl --assess --type install -vv "$pkg" 2>&1) || {
    echo "error: spctl rejected $pkg" >&2
    printf '%s\n' "$assessment" >&2
    exit 1
}
printf '%s\n' "$assessment"
case "$assessment" in
    *accepted*) ;;
    *) echo "error: spctl did not report accepted" >&2; exit 1 ;;
esac
