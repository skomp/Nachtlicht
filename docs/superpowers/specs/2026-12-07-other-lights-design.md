# Other lights: MagSafe LED per profile, keyboard link (design)

Date: 2026-12-07. Pieces 2 and 3 of skomp/Nachtlicht#3, as narrowed by the
owner. Measurements: `docs/spikes/2026-12-07-magsafe-led.md`. Mockups
(`.superpowers/brainstorm/94974-1796659326/content/`): `profile-lights.html`
(option A, the MagSafe switch), `keyboard-link.html` (option B, with the
row moved into "Other lights").

## Intent (owner)

The MagSafe LED is "extremely bright and annoying in a room where I want to
sleep", and the laptop must still charge. The keyboard light stays in macOS's
hands: no keyboard controls in Nachtlicht (owner: "what I don't want are the
keyboard controls"), only a way to reach its system settings.

## Goals

1. **MagSafe LED is an option of the Extended installer.** The Extended pkg
   offers "MagSafe LED control" under Customize, off by default. Installed
   without it, Settings and the popover show **no trace of MagSafe**.
2. **Per profile (with the option):** Settings > Schedule, each profile tab,
   a switch "Turn off MagSafe LED · charging continues" in the profile's card.
   Off = macOS decides (green/amber). Default: on for Night, off for the
   other three. A config without the key reads as these defaults.
3. **Popover, section "Other lights"** under "Screen":
   - (with the option) a "MagSafe LED" switch row: on = lit, as macOS shows
     it. It behaves like the screen sliders: while following the schedule a
     change is an override (same expiry, same Resume); with Follow schedule
     off it sets the Manual value; "Save to <phase>" copies it into the
     phase with the screen values, and the Save row appears when the LED
     differs from the phase too.
   - (both builds) a menu row **"Keyboard Light Settings… ↗"** that opens
     System Settings > Keyboard (`x-apple.systempreferences:com.apple.Keyboard-Settings.extension`;
     the owner confirmed that page holds "Keyboard brightness" and "Turn
     keyboard backlight off after inactivity"). Not in Settings > Schedule:
     that would imply it is scheduled (owner).
   - The section appears in the standard build too, then with only the
     keyboard row.
4. **Hand back:** when Nachtlicht stops wanting the LED off (a profile that
   leaves it to macOS, Nachtlicht turned off, quit or crash), the LED goes
   back to system control.

## Rules from the measurements

- SMC key `ACLC`, one byte: `01` off, `00` system (`03` green, `04` amber are
  what macOS writes). Off works while charging; charging continues.
- Writing needs root.
- A replug resets the LED to system, so "off" is re-applied after every
  power-source change (owner asked for this explicitly). The helper listens
  for power-source notifications itself, so this works without the app's
  window. Unmeasured: whether macOS writes the LED a moment after the
  notification, and whether "charged" (amber → green) resets it too. So
  after each notification the helper re-applies at once and again after
  1 s and 5 s; the owner tests replug and charge-to-full on the build.

## Transitions and states

- The LED goes off at the **start** of a fade into a profile that turns it
  off, and is handed back at the **end** of a fade into one that does not.
- Nachtlicht turned off (header switch, "Turn off for"): handed back.
- An exception app in front does not affect the LED (my call: exceptions
  exist for colour-accurate work on screen).

## Approaches

- **Chosen: a helper installed by the pkg (owner).** The pkg runs as root
  anyway. With the option chosen, it installs a small helper as a launch
  daemon (`/Library/PrivilegedHelperTools/`, `/Library/LaunchDaemons/`).
  - It accepts exactly two commands over XPC (its Mach service): "LED off"
    and "LED system".
  - It re-applies "off" itself after a power-source change.
  - It returns the LED to system control when the app's connection ends, so
    a quit or crash never leaves it off.
  - It does not check the caller (my call: with ad-hoc signing there is no
    team ID to check, and the worst any local process can do is darken or
    restore an LED).
  - The app shows the MagSafe controls only when the helper answers.
  - Uninstall (README) removes the helper and its plist.
- Rejected: `SMAppService` daemon registration (needs approval in Login Items
  and is unproven with ad-hoc signing; owner: "not worth it"); `sudo` per
  switch (a password at every replug); keyboard controls (owner).

## Non-goals

- Keyboard light control of any kind; Nachtlicht never calls the keyboard
  APIs (the measurements stay in the spike doc for reference).
- The MagSafe LED in the standard (sandboxed) build.
- LED colours other than off and system.

## Left to the builder

- Config field names and the schema migration (3 → 4).
- The pkg choice mechanics (`productbuild` Distribution choices) and the
  helper's bundle id and Mach service name.
- How the app detects the helper (XPC ping at launch and on popover open).
- SF Symbols for the popover rows.

## Outcome (2026-12-07, branch `feat/magsafe-led`)

Built from `docs/superpowers/plans/2026-12-07-magsafe-led.md`; installed and
tested on hardware by the owner, not by the builder (writing the SMC needs root).

- Config: `magSafeLEDOff` per profile, `manualMagSafeLEDOff`, and an optional
  LED value on an override. No schema bump: a file without the keys reads Night
  = off, the others and Manual = system.
- Helper: `NachtlichtLEDHelper`, Mach service and code-signing identifier
  `io.github.skomp.nachtlicht.led-helper`. It hands the LED back at start, on
  SIGTERM and when the last connection that wanted it off ends. After a
  power-source notification it reads `ACLC` now, after 1 s and after 5 s, and
  writes `01` again only when macOS changed it, logging each case (`log stream
  --predicate 'subsystem == "io.github.skomp.nachtlicht" AND category ==
  "LEDHelper"'`), which answers the open replug and full-charge questions.
- It rides inside the Extended app (`Contents/Library/LaunchServices`) and
  `build-pkg.sh` installs it from there only when "MagSafe LED control" is
  chosen under Customize.
- Save keeps an LED value only when the user set one (popover switch or Manual).
  A slider-only override leaves the profile's LED as it was, so a Save during the
  fade out of Night, when the LED is still off, does not copy "off" into
  Morning.
- No SF Symbols: the rows are text, like the other popover rows.
