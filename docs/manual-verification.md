# Manual verification

Checks that need a real display and cannot be automated. Tick each item on the
target Mac and fill in the result and date.

For the order to run them in, see `docs/manual-test-plan.md`.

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
| 19 | [x] | Press "Use current location" | Permission prompt, then the coordinates are filled in | coordinates filled in, sunrise and sunset plausible for Hamburg (Extended 0.9.9) — 2026-12-06 |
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

## M3a: displays, exceptions and shortcuts

**Before testing M3a, back up `config.json`** (its path is given in the M1 section).
M2 cannot read the v3 file M3a writes after the first change.

Setup: build the M3a app and install it over M2 only after the M2 checks are
done. Turn Night Shift off and quit f.lux first. The emergency reset is still
**⌃⌥⌘0**. Items 29 to 37 and 40 need an external display. Fill in the Result
line of each item.

Default shortcuts (all ⌃⌥⌘): 0 emergency reset, P enable or disable, ← warmer,
→ cooler, ↑ brighter, ↓ dimmer, D toggle deep red. A step is 25 mired for
temperature and 5 points for brightness.

### Displays

**29. Connect an external display while warm.** Set a warm tint, then connect the display.
Expected: the external display is tinted within 1 s. The built-in display is unchanged.
Result:

**30. Sync off, different settings per display.** In Settings > Displays switch "Sync displays" off. With two displays online, the popover then shows a "Display" picker (it appears only when more than one display is online and Sync is off). Pick each display and set a different temperature and brightness.
Expected: each display keeps its own values.
Result:

**31. Unplug and re-plug.** With item 30 set, unplug the external display and plug it in again.
Expected: it returns with its own settings. The Displays tab shows "(not connected)" while it is unplugged, with a Forget button.
Result:

**32. Rearrange displays.** Drag the displays into a new order in System Settings > Displays.
Expected: no change in tint or settings.
Result:

**33. Force Overlay on the built-in display.** In Settings > Displays set Renderer to Overlay for the built-in display.
Expected: the display dims and tints and the row shows "Overlay". The mouse passes through the overlay. It does not appear in a screenshot. It covers a full-screen app. Switching back to Automatic removes it.
Result:

**34. Overlay colour.** Set the overlay to 1900 K at brightness 60 %. Judge the display on a white page and on a black page.
Expected: a white page looks dim orange-red, with blue reduced but not removed. A black page looks visibly lifted to a dark red-grey, not true black. The overlay cannot remove blue light, only tint it.
For reference: the composite on white is about (0.30, 0.15, 0.15) and on black about (0.15, 0, 0).
Note: the owner decides whether to raise the limits (alpha 0.85, black lift 0.15) after this check.
Result:

**35. Exclude a display.** Turn on "Exclude from adjustments" for one display.
Expected: that display goes neutral and the other keeps its tint. Turning it off returns the tint.
Result:

**36. Per-display override.** With sync off and Automatic on, move a slider for one display.
Expected: only that display changes, and the status reads "Manual until …". "Resume schedule" returns it to the schedule.
Result:

**37. Sleep and wake with two displays.** Warm tint on both displays, sleep the Mac for 1 minute, wake.
Expected: both displays are tinted right after wake with their own settings. An overlay display shows its overlay again.
Result:

### Exceptions

**38. Add an exception.** In Settings > Exceptions press Add and choose a running app. Bring it to the front.
Expected: all displays fade to neutral within about 1 s and the status reads "Paused while <app> is in front". Switching to another app fades the current profile back in. Remove the exception with the − button.
Result:

### Shortcuts

**39. Every default shortcut.** Press each default shortcut with the popover closed.
Expected: ⌃⌥⌘P disables, and again enables. ⌃⌥⌘← warms and ⌃⌥⌘→ cools by one step. ⌃⌥⌘↑ brightens and ⌃⌥⌘↓ dims by one step. ⌃⌥⌘D toggles deep red. ⌃⌥⌘0 restores the display and disables Nachtlicht. With sync off, steps change the display selected in the popover.
Result:

**40. Emergency reset with an overlay active.** Keep item 33 active, then press ⌃⌥⌘0.
Expected: the overlay disappears and Nachtlicht is disabled.
Result:

**41. Rebind a shortcut and relaunch.** In Settings > Shortcuts click "Warmer" and press ⌃⌥⌘W. Quit and relaunch.
Expected: the row shows ⌃⌥⌘W and it works after relaunch.
Result:

**42. Bind a shortcut another app uses.** Record a combo that another app already uses as a global shortcut.
Expected: the row shows "Unavailable — another app uses this shortcut". Nothing else breaks.
Result:

**43. Try to bind ⌘W.** Click a row and press ⌘W.
Expected: it is rejected with "Use ⌃ or ⌥ as well — ⌘ alone clashes with app shortcuts". The recorder keeps recording. Esc cancels.
Result:

**44. Duplicate binding.** Click "Cooler" and press the combo of "Warmer".
Expected: rejected with "Already used by Warmer".
Result:

**45. Close Settings while recording.** Click a shortcut so it shows "Type shortcut…", then close the Settings window.
Expected: the hotkeys work again at once (try ⌃⌥⌘↑).
Result:

**46. Open the popover while recording.** Click a shortcut so it records, then click the menu bar icon to open the popover.
Expected: recording cancels, because the Settings window loses focus, and the row shows its old binding. The hotkeys work again.
Result:

**47. Emergency reset fallback.** Bind the emergency reset to a combo another app already holds, then relaunch.
Expected: ⌃⌥⌘0 still works, and the row shows "Your shortcut is unavailable; using ⌃⌥⌘0".
Result:

### Config compatibility

**48. Launch with an M2 config, change nothing.** With the M2 `config.json` in place (ideally one with an expired disable or override), launch M3a, change nothing, quit.
Expected: `config.json` is unchanged (still `"schemaVersion":2`; compare with the backup).
Result:

## M3b: ambient light and flicker reduction

Use the Extended build for items 49 to 59 and 61 to 63. Item 60 uses the standard build.

**49. Cover the sensor.** In Settings > Ambient & Backlight turn on "Adapt brightness to room light". Cover the camera area with a finger.
Expected: the screen dims gently within about 10 to 20 s, and the readout shows a lower lux and a factor near the dark-room value. Uncovering brings the brightness back in the same way.
Result:

**50. Turn ambient off.** With the screen dimmed by item 49, turn the toggle off.
Expected: the screen returns to the plain profile brightness.
Result:

**51. Sensitivity.** With ambient on, set Sensitivity to its lowest value, then its highest, in the same room light.
Expected: at the lower setting the same light gives a brighter screen than at the higher one.
Result:

**52. Turn flicker reduction on.** Note your usual brightness (at or below the fixed level). Turn on "Keep the backlight at a fixed level".
Expected: the backlight moves to the set level within about 1 s, and the screen does not look brighter or darker afterwards.
Result:

**53. Brightness key while pinned.** With item 52 active, press a brightness key.
Expected: the screen changes as for a normal key press, and the level stays there (it is not pulled back). The slider shows the new level after about 1 s. Keys cannot take the level below 10 %.
Result:

**54. Auto-brightness drift.** Turn on auto-brightness in System Settings, keep item 52 active, then cover the sensor.
Expected: the backlight drifts, then returns to the fixed level within a few seconds after the drift ends.
Result:

**55. Leaving the mode.** Pin the backlight, then in turn: turn the toggle off; disable Nachtlicht; press ⌃⌥⌘0; quit Nachtlicht.
Expected: each brings back the level you had before the pin. The toggle and disable fade over about 1 s. The emergency reset and quit restore it at once.
Result:

**56. Kill while pinned.** Pin the backlight, then run `kill -9` on Nachtlicht and relaunch it.
Expected: the earlier level is restored at launch.
Result:

**57. Lid closed with an external display.** Pin the backlight with an external display attached. Close the lid, wait 10 s, then open it.
Expected: no level is lost. Your earlier level is restored or kept (never the fixed level saved as yours). Turning the mode off afterwards returns your own level.
Result:

**58. Sleep and wake while pinned.** Pin the backlight, sleep the Mac for 1 minute, then wake it.
Expected: the fixed level is back within a few seconds after wake, and no level is lost. A brightness key after that still works.
Result:

**59. Notification-driven re-pin.** With item 52 active, change the light so auto-brightness shifts the level by a few percent, then press one brightness key.
Expected: the small drift is put back after about 0.5 s of calm. The key press is adopted as the new level and not fought. No delay or lag builds up in the menu bar.
Result:

**60. Standard build.** Open Settings in the standard build.
Expected: there is no "Ambient & Backlight" tab, and no light sensor or backlight activity.
Result:

**61. Exception app while pinned.** Pin the backlight (item 52) at night with a warm profile, then bring an app from your exception list to the front.
Expected: no flash. The tint goes at once, and the brightness stays even while the backlight fades back over about 1 s. Bringing another app to the front pins again without a jump.
Result:

**62. One brightness key while pinned.** With item 52 active and auto-brightness off, press the brightness-down key once.
Expected: the screen dims by one step and stays there. The fixed level in Settings follows the key once, about 1 s later; it is not pulled back and there is no fight or flicker.
Result:

**63. Launch with the lid closed.** With an external display attached and the lid closed, launch the Extended build. Open Settings > Ambient & Backlight, then open the lid.
Expected: the flicker reduction section is there. After the lid opens, turning the mode on fades the backlight to the fixed level, and turning it off returns your own level.
Result:

## M4: hardening and distribution

**64. `migrate-config.sh`.** Back up `~/Library/Containers/local.nachtlicht.app/` first. Launch the new standard build once, quit it, then run `scripts/migrate-config.sh --dry-run` and then `scripts/migrate-config.sh`. Launch it again.
Expected: the dry run changes nothing and lists what it would copy. After the real run the old settings are present in the new container, the old container is untouched, and Extended's `~/Library/Application Support/Nachtlicht/` is unchanged.
Result:

**65. Performance run: standard idle.** Run `scripts/measure.sh` for the "Standard idle" row of `docs/performance.md`.
Expected: the row meets the pass limits (CPU below 0.5 %, wake-ups below 1 per second, memory below 100 MB) and is recorded in `docs/performance.md`.
Result:

**66. Performance run: Extended idle.** Run `scripts/measure.sh` for the "Extended idle" row.
Expected: the row meets the pass limits and is recorded.
Result:

**67. Performance run: Extended, ambient on.** Run `scripts/measure.sh` for the "Extended, ambient on" row.
Expected: the row meets the pass limits and is recorded.
Result:

**68. Performance run: Extended, pinned.** Run `scripts/measure.sh` for the "Extended, pinned" row, with auto-brightness off.
Expected: the row meets the pass limits and is recorded.
Result:

**69. Force quit and `kill -9`.** With a warm tint on, force quit Nachtlicht from Activity Monitor. Repeat with `kill -9` on the Extended app while the backlight is pinned, then launch it again.
Expected: after each, the screen is usable (colours restored by macOS). After the Extended `kill -9`, the earlier backlight level returns at the next launch.
Result:

**70. Corrupted config.** Quit Nachtlicht, replace `config.json` with text that is not JSON, and launch it.
Expected: the popover shows the recovery notice and defaults are used. Dismiss hides the notice, and it does not return until the next unusable config.
Result:

**71. VoiceOver and keyboard.** With VoiceOver on, walk through the popover and then each Settings tab. Then repeat using only the keyboard.
Expected: every control is announced with a label and, where it has one, its value. Everything can be reached and operated from the keyboard. See `docs/accessibility.md`.
Result:

**72. M1 and M2 compatibility, standard and Extended.** In both builds on a laptop, check tint, schedule, emergency reset (⌃⌥⌘0), and in Extended the light sensor and backlight pinning.
Expected: they work as in M1 and M2.
Result:

**73. Flicker section on a desktop.** On a Mac without a built-in display, open Settings > Ambient & Backlight in the Extended build.
Expected: the flicker reduction section is hidden. Ambient settings are unaffected.
Result:

**74. Flicker section in clamshell mode.** On a MacBook with an external display and the lid closed, open Settings > Ambient & Backlight in the Extended build.
Expected: the flicker reduction section is present.
Result:

**75. First release: CI.** Run the CI workflow on the self-hosted runner (Actions, CI, Run workflow; see "Running CI" in `docs/ci.md`).
Expected: the CI workflow passes.
Result:

**76. First release: draft.** Prerequisites: the work is merged on `main`, the tag `vX.Y.Z` is pushed, and all seven secrets are set (`docs/ci.md`). Run the release procedure in `docs/ci.md` ("Release procedure").
Expected: the release workflow produces a draft with `Nachtlicht-Extended-<version>.pkg` and its `.sha256`, and the notes point to the Install section of the README.
Result:

**77. First release: install on a second Mac.** Download the `.pkg` on a second Mac and open it.
Expected: it opens without a Gatekeeper warning and installs into `/Applications`.
Result:

**78. First release: install over a running copy.** With Extended running and the backlight pinned, install the `.pkg` over it.
Expected: the backlight is restored, the app is replaced, and the install succeeds. If it fails, `/var/log/install.log` holds the reason (the installer window shows only a generic failure).
Result:

**79. First release: hardened runtime.** Launch the installed app and use ambient light and flicker reduction.
Expected: both still work under the hardened runtime, which confirms the `dlopen` assumption. Also check that "Use current location" works in the signed release.
Result:

**80. First release: notarisation.** Run `spctl --assess --type execute -vv "/Applications/Nachtlicht Extended.app"`.
Expected: the output says `accepted` and `source=Notarized Developer ID`.
Result:

**81. Remove the runner.** Before the repository goes public, remove the self-hosted runner (`docs/ci.md`).
Expected: the runner no longer appears in the repository's runner list.
Result: passed 2026-12-07. No runner was ever registered: `gh api repos/skomp/Nachtlicht/actions/runners` returned `total_count: 0` before the repository went public.

**82. Ad-hoc hardened runtime (before the first release).** Build Extended locally (`bash scripts/build-app.sh --flavour extended`), then run `codesign --force --sign - --options runtime --entitlements Resources/NachtlichtExtended.entitlements "build/Nachtlicht Extended.app"` and launch it. Use "Use current location", ambient light and flicker reduction.
Expected: all three work under the hardened runtime, which confirms the `dlopen` assumption before an Apple account exists.
Result: 2026-12-06, Extended 0.9.9 (ad-hoc, hardened runtime): "Use current location" works. Ambient light and flicker reduction not yet checked.

## Schedule preview

**83. Tab order.** Open Settings.
Expected: the tabs read General, Schedule, Location, Displays, Ambient & Backlight (Extended only), Exceptions, Shortcuts; Settings opens on General; no » overflow button.
Result:

**84. Preview a profile.** During the day, open Settings > Schedule and move the Evening brightness slider.
Expected: the screen fades to the Evening look (its temperature, brightness and deep red together) and fades back about 6 s after the last change; keeping the slider moving keeps the preview up.
Result:

**85. Preview while disabled, and ending early.** Disable Nachtlicht, then move a Night slider; then move it again and close Settings within 6 s.
Repeat the "move, then within 6 s" part once each for: the red close button, ⌘W, ⌘H (hide), and the emergency reset shortcut.
Expected: the Night look shows although Nachtlicht is disabled and returns to off afterwards. The close button, ⌘W and the emergency reset end the preview at once. ⌘H may leave it until the 6 s are up (known; note what you see).
Result:

**86. Where am I.** Open Settings > Schedule at different times (day, a fade, evening).
Expected: the bar has the headline "Today's schedule"; each profile's sliders sit under a bold heading with clear space above it; the bar's colours match the screen through the day, the line sits at the current time, the sentence names what is on screen, the headings show only the profile name (plus "previewing" during a preview), and the headings are about 2 pt bigger than the text. In summer (sunset after Night's start) the bar shows no Evening.
Result:

**87. Live edit of the profile on screen.** With Automatic on and nothing else in front, move a slider of the profile the sentence under the bar names.
Expected: the screen follows the slider directly; no banner, nothing changes back after 6 s. Moving a slider of another profile first and then the active one ends that preview at once.
Result:

**88. Visible preview.** Move a slider of a profile that is not on screen; also do it while a manual adjustment from the popover is in force (the sentence then says "Now: Manual until …"), editing the active profile.
Expected: a filled, accent-coloured banner slides in at the bottom of the window and stays there while you scroll; it reads "Previewing <profile>. Back to the current look in N s.", counts down with a draining bar, the heading says "previewing", Stop preview ends it at once, and the screen goes back to the current look (the manual one in the second case). Resume schedule under the bar ends the manual adjustment.
Result:

## Installer

**89. Upgrade while running.** With Nachtlicht Extended running and tinting the screen, open a newer `.pkg` and install it. Then repeat with the app quit.
Expected: the tint goes away during the install and comes back by itself shortly after it finishes (menu bar icon back, settings kept). With the app quit beforehand, it stays closed. The last page says the app starts again by itself if it was running.
Result: 2026-12-06, 0.9.x test installers on the owner's Mac: the running app came back by itself after the install. Not yet checked: the app stays closed when it was quit beforehand.

## MagSafe LED (Extended, with "MagSafe LED control")

Watch the helper while testing: `log stream --predicate 'subsystem == "io.github.skomp.nachtlicht" AND category == "LEDHelper"'`.

**90. Install option.** Install the Extended pkg once without the option, then again with "MagSafe LED control" ticked on the "Installation Type" step.
Expected: without it, no "MagSafe" anywhere in the popover or Settings, but "Other lights" with Keyboard Light Settings… is there. With it, the popover shows a MagSafe LED switch and every profile tab shows "Turn off MagSafe LED · charging continues" (on for Night only).
Result:

**91. Switch and charging.** With MagSafe charging, turn the popover's MagSafe LED switch off.
Expected: the LED goes dark within a second, the Mac keeps charging (`pmset -g batt` says charging), Follow schedule shows "Paused until …" with Resume; Resume brings the LED back (if the profile leaves it to macOS).
Result:

**92. Replug.** With the LED off, unplug MagSafe, wait 5 s, plug it back in.
Expected: the LED may flash amber or green, then goes dark again within about 5 s. The log names the delay at which it rewrote `01`.
Result:

**93. Full charge.** Leave the LED off until the battery is full (amber to green), or an optimised-charging pause.
Expected: the LED stays dark (or goes dark again within 5 s). Note what the log says.
Result:

**94. Hand back.** With the LED off: turn Nachtlicht off; turn it on; quit Nachtlicht; start it; `kill -9` it.
Expected: off → LED back at once; on → dark again; quit → back; start → dark (if the profile wants it); kill -9 → back within a second.
Result:

**95. Fades.** Set a profile with the LED off to start in a few minutes with a long fade, then one without it after that.
Expected: the LED goes dark at the start of the fade into the first and comes back only at the end of the fade into the second.
Result:

**96. Keyboard row.** Press Keyboard Light Settings… in both builds.
Expected: System Settings opens on Keyboard with "Keyboard brightness".
Result:

**97. Availability on open.** Start Nachtlicht Extended, then boot out the helper (`sudo launchctl bootout system/io.github.skomp.nachtlicht.led-helper`) and open the popover; bootstrap it again and reopen the popover.
Expected: the MagSafe switch disappears and comes back.
Result:

## Popover menu rows

**98. Whole row opens the menu** (Nachtlicht#4). Open the popover and click "Turn off for" in the empty middle of the row, then near its left and right edges. With two displays and "Sync displays" off, do the same on the "Display" row.
Expected: every click inside the grey hover highlight opens the menu; the highlight still appears on hover. Pick nothing (press Esc) unless you want Nachtlicht off.
Result: 2026-12-12, Extended 1.1.1 test installer on the owner's Mac: passed for "Turn off for". Display row not checked (one display).

## Start the next phase early

Easiest before the wake time, with Night on screen. Watch the fade with the popover open; the sliders move.

**99. Start now.** Before 07:00 (default wake time), open the popover and press Start now beside "Morning at 07:00".
Expected: the header says "Night → Morning", the card "Morning started early" in orange with Resume. The screen fades to Morning over 30 min (no jump at the click), then the header says "Morning". At 07:30 the card says "Day at …" again and the screen does not change.
Result:

**100. Resume.** Start Morning early, wait a few minutes, press Resume.
Expected: a short animated change back to the schedule's look (Night); the card shows "Morning at 07:00" and Start now again.
Result:

**101. Slider during the fade.** Start Morning early, then move the brightness slider during the fade.
Expected: the fade stops; the card says "Paused until 07:30" with Resume; "Save to Night" is offered (the schedule is back in Night under the override).
Result:

**102. Quit and relaunch.** Start Morning early, wait until the fade has finished, quit Nachtlicht and start it again.
Expected: Morning is still on screen and the card still says "Morning started early".
Result:

**103. MagSafe LED (Extended, with the option).** With Night's LED off, start Morning early.
Expected: the LED stays dark during the 30 min fade and comes back when the fade ends.
Result:

**104. Shortcut.** Set a shortcut for "Start next phase" in Settings > Shortcuts, then press it before the wake time.
Expected: the same as pressing Start now. Pressing it again during the fade changes nothing.
Result:
