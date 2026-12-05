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
| 13 | [ ] | Quit; replace `config.json` with garbage; launch | App launches with defaults (3400 K, 100 %, deep red 0 %, floor 3 %), no crash; `config.json.corrupt` exists next to `config.json` | |
| 14 | [ ] | Enable first, confirm tint. Take a screenshot while tinted | Screenshot shows no tint | |
| 14b | [ ] | While tinted, `kill <pid>` (SIGTERM) | Display restores; last setting change was saved | |
| 15 | [ ] | Leave the app idle in Activity Monitor for 1 min | CPU 0.0 % | |

Settings file (sandboxed standard build):
`~/Library/Containers/local.nachtlicht.app/Data/Library/Application Support/Nachtlicht/config.json`
(unsandboxed: `~/Library/Application Support/Nachtlicht/config.json`).

## M2: automation

Setup: build the M2 app and install it over M1 only after the M1 checks are
done. Turn Night Shift off and quit f.lux first. The emergency reset is still
**⌃⌥⌘0**.

Defaults used below: Morning starts at wake time (07:00) with a 30 min fade;
Day at sunrise, 60 min; Evening at sunset, 60 min; Night at bedtime 23:00 − 60
min = 22:00, 45 min. Without a location, or in polar day or night, sunrise is
07:00 and sunset is 19:00. A fade starts at its anchor.

| # | Done | Check | Expected | Result / date |
|---|------|-------|----------|---------------|
| 16 | [ ] | First launch of M2 over the M1 config | Manual mode with the previous values. `config.json` shows `schemaVersion` 2 only after the first change | |
| 17 | [ ] | Switch Automatic on | The current profile is applied with a short fade | |
| 18 | [ ] | Set the location by hand | Sunrise and sunset captions are plausible | |
| 19 | [ ] | Press "Use current location" | Permission prompt, then the coordinates are filled in | |
| 19b | [ ] | Rebuild and reinstall, press "Use current location" again | macOS may ask for location permission again (ad-hoc signing); this is expected | |
| 20 | [ ] | Set Evening to a Time anchor 2 min from now, transition 10 min or more | Smooth fade, no visible steps. Note: the fade steps every 15 s without animation, so very short fades (under 10 min) may step visibly | |
| 21 | [ ] | Move a slider while Automatic is on | Status reads "Manual until …" (the override ends when the next profile's fade has finished, after 1 h or after 3 h, as set in General settings; no snap back to the previous profile). "Resume schedule" returns to the schedule with a fade | |
| 22 | [ ] | Sleep the Mac for 1 minute, then wake | The tint is present right after wake | |
| 23 | [ ] | Lock and unlock | The tint is present | |
| 24 | [ ] | Warm tint on: connect or disconnect a display, or change the resolution | The tint stays and does not get stronger | |
| 25 | [ ] | Change the time zone in System Settings | The profile updates | |
| 26 | [ ] | In summer with a location set, open Settings | Morning shows "Skipped today (…)". The screen goes from Night straight to Day at wake time | |
| 27 | [ ] | Launch at login on, log out and in | The app starts with the right profile | |
| 28 | [ ] | Stable period, Activity Monitor | CPU 0.0 % and no steady wake-ups. Inside a transition the timer fires only every 15 s ("Idle Wake Ups") | |
