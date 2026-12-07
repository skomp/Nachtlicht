#!/usr/bin/env bash
# The MagSafe LED helper's installer scripts, in dry-run mode only: they never
# touch launchd here, and both always exit 0.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

pre="$root/scripts/pkg/led-helper/preinstall"
post="$root/scripts/pkg/led-helper/postinstall"
[ -x "$pre" ] || fail "preinstall not executable"
[ -x "$post" ] || fail "postinstall not executable"

# Not loaded on a test machine (and a non-root launchctl print cannot see it): nothing to do.
out=$(NACHTLICHT_HELPER_DRY_RUN=1 bash "$pre" /pkg / / /)
case "$out" in
    "not loaded: io.github.skomp.nachtlicht.led-helper" | "would boot out: system/io.github.skomp.nachtlicht.led-helper") ;;
    *) fail "preinstall dry run: $out" ;;
esac

out=$(NACHTLICHT_HELPER_DRY_RUN=1 bash "$post" /pkg / / /)
assert_eq "would bootstrap: system /Library/LaunchDaemons/io.github.skomp.nachtlicht.led-helper.plist" "$out" "postinstall dry run"

out=$(NACHTLICHT_HELPER_DRY_RUN=1 bash "$post" /pkg /Volumes/Other /Volumes/Other /)
assert_eq "not the running system (/Volumes/Other): nothing to load" "$out" "postinstall on another volume"

plutil -lint -s "$root/scripts/pkg/led-helper/io.github.skomp.nachtlicht.led-helper.plist" || fail "daemon plist invalid"
pb=/usr/libexec/PlistBuddy
plist="$root/scripts/pkg/led-helper/io.github.skomp.nachtlicht.led-helper.plist"
assert_eq "io.github.skomp.nachtlicht.led-helper" "$($pb -c 'Print :Label' "$plist")" "label"
assert_eq "true" "$($pb -c 'Print :MachServices:io.github.skomp.nachtlicht.led-helper' "$plist")" "Mach service"
assert_eq "false" "$($pb -c 'Print :RunAtLoad' "$plist")" "RunAtLoad"
assert_eq "/Library/PrivilegedHelperTools/io.github.skomp.nachtlicht.led-helper" \
    "$($pb -c 'Print :ProgramArguments:0' "$plist")" "program"
echo "PASS"
