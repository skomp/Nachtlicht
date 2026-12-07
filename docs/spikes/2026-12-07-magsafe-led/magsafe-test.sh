#!/bin/bash
# MagSafe LED spike. Run with the MagSafe cable plugged in:
#   sudo bash docs/spikes/2026-12-07-magsafe-led/magsafe-test.sh (after: clang -O2 -framework IOKit -o smcled smcled.c in that folder)
# Steps through ACLC values, waits for Enter after each, logs what you saw and
# whether the Mac is still charging. Always restores 00 (system control) at the end.
set -u
here=$(cd "$(dirname "$0")" && pwd)
smc="$here/smcled"
log="$here/magsafe-test.log"
[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }
trap '"$smc" write ACLC 00 >/dev/null; echo "restored ACLC=00 (system control)"' EXIT

state() {
    echo "  $("$smc" read ACLC)"
    echo "  $(pmset -g batt | sed -n 2p | sed 's/^ *//')"
    ioreg -r -c AppleSmartBattery -d1 | grep -E '"(ExternalConnected|IsCharging)"' | sed 's/^ */  /'
}

{
    echo "== $(date) $(sysctl -n hw.model)"
    echo "-- before"; state
} | tee -a "$log"

for v in 01 03 04 00; do
    "$smc" write ACLC "$v" | tee -a "$log"
    sleep 2
    state | tee -a "$log"
    read -r -p "ACLC=$v. What does the LED show (off/green/amber/other)? " seen
    echo "  seen: $seen" >>"$log"
done

echo "-- persistence: setting 01 (off). Unplug, wait 5 s, plug back in, then press Enter."
"$smc" write ACLC 01 >/dev/null
read -r -p "Done replugging? What does the LED show now? " seen
{ echo "-- after replug with 01"; state; echo "  seen: $seen"; } | tee -a "$log"
echo "Log: $log"
