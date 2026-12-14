# Manual test plan

How to work through `docs/manual-verification.md` with the Extended build
installed from a test `.pkg` (0.9.8 or later). The checklist holds the steps and
expected results. This plan puts the open items in an order that needs the
least setup and the fewest restarts. The numbers are checklist item numbers.

Written 2026-12-06. Items 1–5 have passed. Item 89 has partly passed.

## Before every session

- Turn Night Shift off and quit f.lux.
- The emergency reset is **⌃⌥⌘0**. It restores the screen and disables
  Nachtlicht.
- The Extended settings file is
  `~/Library/Application Support/Nachtlicht/config.json`. Copy it somewhere
  safe before sessions F and H.
- To report, tell Claude one line per item: `29 ok`, or
  `33 fail: overlay stays after switching back`. Claude records the results in
  the checklist.

## Session A: basics and safety (about 20 min, built-in display)

Any time of day. Start with Automatic off and a visible warm tint.

| Order | Items | Note |
|---|---|---|
| 1 | 7, 8, 14b | Quit, `kill -9`, `kill` (SIGTERM): the screen always comes back |
| 2 | 9, 10 | Emergency reset at deep red and floor, then relaunch |
| 3 | 11 | Shift at launch |
| 4 | 12 | Settings survive a relaunch |
| 5 | 14 | A screenshot has no tint |
| 6 | 6 | Disable for 15 min. Run session C while you wait |
| 7 | 15 | Idle CPU. Do this last, with the popover closed |

Item 13 is replaced by item 70 (session F) for the Extended build.

## Session B: schedule (about 30 min, plus checks at set times)

| Order | Items | Note |
|---|---|---|
| 1 | 17, 18 | Turn Automatic on and set the location by hand |
| 2 | 19 | Use current location. Item 82 asks for the same check |
| 3 | 83, 86 | Tab order, the bar, the headline and the headings |
| 4 | 84, 85, 87, 88 | Preview, live edit and the banner at the bottom |
| 5 | 20 | A fade to a Time anchor 2 min from now. Set Evening back afterwards |
| 6 | 21 | Manual override and Resume schedule |
| 7 | 22, 23 | Sleep and wake, lock and unlock |
| 8 | 25 | Change the time zone, then change it back |
| 9 | 28 | CPU and wake-ups with Automatic on: once in a steady period, once during a fade |
| 10 | 27 | Launch at login. Do this at the end of the day |

At set times (Hamburg, December): look once during the Evening fade (from
sunset, about 16:00, for 60 min) and once at Night (from 22:00). The bar, the
screen and the sentence must agree (item 86).

Summer only (late April to late August): item 26 and the "no Evening" part of
item 86.

## Session C: shortcuts and exceptions (about 20 min, built-in display)

| Order | Items | Note |
|---|---|---|
| 1 | 39 | Every default shortcut, with the popover closed |
| 2 | 43, 44, 45, 46 | Recorder rules |
| 3 | 41 | Rebind and relaunch. Set "Warmer" back afterwards |
| 4 | 42, 47 | A combo another app holds. You need an app with a global shortcut |
| 5 | 38 | Add an app as an exception, bring it to the front, remove it |

## Session D: ambient light and flicker reduction (about 40 min, built-in display)

Quiet, even room light helps.

| Order | Items | Note |
|---|---|---|
| 1 | 49, 50, 51 | Ambient light: cover the sensor, turn it off, sensitivity |
| 2 | 52, 62, 53 | Flicker reduction on, then one key, then several keys |
| 3 | 59, 54 | Drift from auto-brightness. Turn auto-brightness on for 54 |
| 4 | 61 | Exception app while pinned. Do it in the evening, with a warm profile |
| 5 | 55 | The four ways to leave the mode |
| 6 | 56, 58 | `kill -9` while pinned, sleep while pinned |
| 7 | 82 | Location, ambient and flicker reduction all work in the installed app (hardened runtime, ad-hoc signed) |

## Session E: external display (about 45 min)

Needs an external display; some items also need the lid closed.

| Order | Items | Note |
|---|---|---|
| 1 | 29, 24 | Plug in while warm; change the resolution |
| 2 | 30, 31, 32 | Sync off, unplug and re-plug, rearrange |
| 3 | 35, 36 | Exclude a display, override one display |
| 4 | 33, 34, 40 | Overlay renderer, its colours, emergency reset over it |
| 5 | 37 | Sleep and wake with two displays |
| 6 | 57, 74, 63 | Lid closed: pinned level kept, flicker section shown, launch with the lid closed |

## Session F: hardening (about 45 min)

| Order | Items | Note |
|---|---|---|
| 1 | 69 | Force quit, and `kill -9` while pinned |
| 2 | 70 | Corrupted config. Restore your copy afterwards |
| 3 | 71 | VoiceOver, then keyboard only, through the popover and every Settings tab |
| 4 | 66, 67, 68 | Performance with `scripts/measure.sh` (Extended idle, ambient on, pinned) |

## Session G: installer (about 10 min)

Ask Claude for a newer test `.pkg` first.

| Order | Items | Note |
|---|---|---|
| 1 | 78 | Install while the backlight is pinned. The level comes back and the app restarts |
| 2 | 89 | The open part: quit the app first and install. The app stays closed |

## Session H: standard build (ask Claude to build it)

The standard build is not installed now. Claude needs your go-ahead to build
and install it.

| Items | Note |
|---|---|
| 60 | No Ambient & Backlight tab |
| 64 | `migrate-config.sh`, only if you still have the old test container |
| 65 | Performance, standard idle |
| 72 | Standard half of the compatibility check |

## Session I: MagSafe LED (about 30 min, plus a full charge)

Ask Claude for an Extended `.pkg` with the helper. Install it with "Installation Type" >
MagSafe LED control. Writing the LED needs root, so these items are the only
test of the helper.

| Order | Items | Note |
|---|---|---|
| 1 | 90 | Install without, then with the option |
| 2 | 96 | Keyboard row (both builds if the standard one is installed) |
| 3 | 91, 94 | Switch, charging, hand back |
| 4 | 92, 97 | Replug; helper unloaded and reloaded |
| 5 | 95 | Fades, with a profile set a few minutes ahead |
| 6 | 93 | Full charge: leave it overnight with `log stream` running |

## Session J: start the next phase early (about 45 min, before the wake time)

Needs a build with the feature (branch `feat/start-next-phase`, or main after it
is merged). Best on a morning when you wake early anyway.

| Order | Items | Note |
|---|---|---|
| 1 | 99 | Start now, watch the fade, look again after 07:30 |
| 2 | 100, 101 | On another morning, or with a profile set a little ahead |
| 3 | 102 | Quit and relaunch during the hold |
| 4 | 103 | Extended with MagSafe LED control |
| 5 | 104 | Set the shortcut first |

## Not now

- **16, 48:** first launch of M2 and M3a over old configs. The builds they
  check are gone.
- **19b, 6b:** optional.
- **73:** needs a Mac without a built-in display.
- **75–81:** first release. They need the Apple Developer account, the
  secrets and the self-hosted runner.

## Suggested order

A and C on one evening (C fills the 15-minute wait in A). B on a day with
time to look in at sunset and at 22:00. D on another evening. Then E, F and G.
H when you want the standard build back.
