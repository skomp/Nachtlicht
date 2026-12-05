# Manual verification

Checks that need a real display and cannot be automated. Tick each item on the
target Mac and fill in the result and date.

## M1: core app

Setup: `scripts/build-app.sh --install`, then open Nachtlicht from
`/Applications`. Turn Night Shift off and quit f.lux first.

Safety first: the emergency reset is **⌃⌥⌘0**. It restores the display and
disables Nachtlicht.

| # | Done | Check | Expected | Result / date |
|---|------|-------|----------|---------------|
| 1 | [x] | Launch | Menu bar icon appears; no Dock icon | confirmed — 2026-12-05 |
| 2 | [x] | Drag temperature slider 6500 K to 500 K | Smooth warming, no flicker, no jumps | smooth — 2026-12-05 |
| 3 | [x] | Temperature at 500 K | Deep red is pure red (no green or blue visible) | pure red — 2026-12-05 |
| 4 | [x] | Brightness 100 % to 0 % | Dims, stops at the safety floor (default 3 %), screen stays readable | stops at floor, readable — 2026-12-05 |
| 5 | [x] | Brightness 30 % | Looks about 30 % as bright as normal; plausible, not nearly black | plausible (earlier darkness was macOS brightness setting) — 2026-12-05 |
| 6 | [ ] | Disable 15 min, wait | Display normal at once; tint returns at expiry and the status line clears | |
| 6b | [ ] | Optional: disable 15 min, sleep the Mac past expiry, wake | Tint returns | |
| 7 | [ ] | Quit from the menu | Display restores to normal | |
| 8 | [ ] | Relaunch, tint on, then `kill -9` the process | macOS restores the display by itself | |
| 9 | [ ] | Deep red plus floor brightness, press ⌃⌥⌘0 | Display restores; popover shows Disabled | |
| 10 | [ ] | Relaunch after item 9 | Stays disabled | |
| 11 | [ ] | Enable first, confirm tint. Quit, hold Shift while launching | Starts disabled (and stays disabled on the next normal launch) | |
| 12 | [ ] | Enable first, confirm tint. Change temperature, brightness and floor; quit; relaunch | All settings survive | |
| 13 | [ ] | Quit; replace `config.json` with garbage; launch | App launches with defaults (3400 K, 100 %, deep red off, floor 3 %), no crash; `config.json.corrupt` exists next to `config.json` | |
| 14 | [ ] | Enable first, confirm tint. Take a screenshot while tinted | Screenshot shows no tint | |
| 14b | [ ] | While tinted, `kill <pid>` (SIGTERM) | Display restores; last setting change was saved | |
| 15 | [ ] | Leave the app idle in Activity Monitor for 1 min | CPU 0.0 % | |

Settings file (sandboxed standard build):
`~/Library/Containers/local.nachtlicht.app/Data/Library/Application Support/Nachtlicht/config.json`
(unsandboxed: `~/Library/Application Support/Nachtlicht/config.json`).

### Known limitation in M1

The app does not yet re-apply the tint after sleep/wake or display changes
(planned for M2). If the tint disappears after waking, toggle Disable and
Enable.
