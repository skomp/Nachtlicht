# Other lights: keyboard backlight and MagSafe LED per profile (design)

Date: 2026-12-07. Pieces 2 and 3 of skomp/Nachtlicht#3. Extended build only.
Measurements: `docs/spikes/2026-12-07-magsafe-led.md`. Mockups
(`.superpowers/brainstorm/94974-1796659326/content/`): `profile-lights.html`
(option A), `popover-final.html` ("Other lights").

> **Revised 2026-12-07 (owner): MagSafe only.** No keyboard controls: the
> owner keeps the keyboard in System Settings. Nachtlicht offers only a
> button that opens System Settings › Keyboard: a menu row "Keyboard Light
> Settings… ↗" in the popover's "Other lights" section, under the MagSafe
> switch (owner: not in Settings › Schedule, which would imply it is
> scheduled). Both builds; without the MagSafe option it is the section's
> only row. Every keyboard rule below is superseded; the
> keyboard measurements stay in the spike doc for reference.

## Intent (owner)

The screen is not the only light at night. The MagSafe LED is "extremely
bright and annoying in a room where I want to sleep", and the laptop must
still charge. The keyboard backlight should follow the profiles too.

## Goals

1. **Per profile, per light: "leave it to macOS" or "Nachtlicht sets it".**
   - Keyboard: a "Set keyboard light" switch and a level slider (0–100 %).
     Switch off: slider greyed, macOS decides.
   - MagSafe: one switch, "Turn off MagSafe LED · charging continues".
     Off means macOS decides (green/amber).
   - Defaults: Night sets keyboard 0 % and LED off; Morning, Day and Evening
     leave both to macOS. A config without these keys reads as the defaults
     (so an upgraded config gets Night's defaults too).
2. **Settings > Schedule:** an "Other lights" card under each profile tab's
   card (option A, owner). Fixed height; the slider is greyed, never hidden.
3. **Popover:** section "Other lights" under "Screen": a Control Center
   slider "Keyboard <n> %" and a "MagSafe LED" switch (on = lit, as macOS).
   They behave like the screen sliders: while following the schedule, a
   change is an override (same expiry, same Resume), and "Save to <phase>"
   saves them with the screen values. With Follow schedule off they set the
   Manual values. The section shows only the lights that exist on this Mac
   (no MagSafe port or no backlit keyboard: that row is absent).
4. **Hand back.** When Nachtlicht stops setting a light (the profile leaves
   it to macOS, Nachtlicht is turned off, or quits), the light goes back to
   what the owner had: the keyboard to the owner's level, the LED to system
   control.

## Rules from the measurements

- **Keyboard level is set** with `setBrightness:fadeSpeed:commit:forKeyboard:`.
  While macOS has the keyboard idle-dimmed, the set goes through
  `suspendIdleDimming:true` → set → `suspendIdleDimming:false`; the level is
  then kept and shows on the next keypress (measured).
- **Nachtlicht never changes** the inactivity delay or "Adjust keyboard
  brightness in low light". A set level holds with the latter on (measured
  over 4 s; whether it later moves the level as the room light changes is
  unmeasured: check in the built app).
- **The owner's level is learned only while the keyboard is lit**
  (`isBacklightDimmedOnKeyboard` false): while dimmed, the level reads 0.
  Nachtlicht remembers the last lit level it saw while it was **not**
  setting the keyboard, persisted (like `flicker.restoreLevel`), and hands
  that back. With no level learned yet, it hands back 50 %. A level read
  while dimmed is never stored (that exact mistake set the owner's keyboard
  to 0 during the spike).
- **MagSafe LED:** SMC key `ACLC` (`01` off, `00` system). Writing needs root;
  a replug resets it to system, so Nachtlicht re-applies on a power-source
  change. Hand back = write `00`.

## Transitions

- Both profiles set the keyboard: the level fades with the screen.
- Into a profile that leaves it to macOS: the level stays at the outgoing
  value until the fade ends, then is handed back.
- From "macOS" into a profile that sets it: fade from the owner's level to
  the target.
- The LED switches at the **start** of a fade into a profile that turns it
  off, and is handed back at the **end** of a fade into one that does not.

## Non-goals

- Exceptions (an app in front pauses the screen) do not affect the lights
  (my call: they exist for colour-accurate work on screen).
- Colour of the keyboard light (white LEDs only) or of the MagSafe LED.
- The standard (sandboxed) build.

## Approaches

**Order (owner, 2026-12-07): keyboard first, then MagSafe.**

- **Keyboard: chosen, in-process** through CoreBrightness, as for the screen
  backlight in `NachtlichtExtended`. No helper needed (measured, unsandboxed,
  no root).
- **MagSafe: an optional component of the Extended installer (owner,
  2026-12-07).** The Extended pkg gets a choice in "Customize", "MagSafe LED
  control", off by default. Chosen, the pkg (which runs as root anyway)
  installs a small helper as a launch daemon
  (`/Library/PrivilegedHelperTools/`, `/Library/LaunchDaemons/`). The app
  shows the MagSafe switches **only when that helper is installed and
  answers**; without it there is no trace of MagSafe in Settings or the
  popover. Uninstall (README) removes the helper too.
- **The helper** accepts exactly two commands over XPC (its Mach service):
  "LED off" and "LED system". It writes `ACLC`, re-applies "off" itself after
  a power-source change (a replug resets the LED), and **returns the LED to
  system control when the app's connection ends**, so a crash or a quit never
  leaves it off. Any local process could send those two commands; the worst
  result is a dark or a normal LED, so the helper does not check the caller
  (my call: with ad-hoc signing there is no team ID to check).
- Rejected: `SMAppService` daemon registration (needs approval in Login Items,
  and unknown with ad-hoc signing; owner: "not worth it"); `sudo` per switch.

## Decided by the owner

- A switch per light in Settings (option A), not a "macOS / Set" choice.
- Popover keyboard slider and LED switch as mocked; override and Save rules
  as for the screen: changing the LED switch in the popover is an override,
  and "Save to <phase>" copies it into the phase.
- MagSafe is an installer option; installed without it, the app shows no
  MagSafe control anywhere.
- The system's keyboard settings stay as they are.

## Left to the builder

- Config field names and the schema migration (schema 3 → 4).
- How the keyboard level is observed (`registerNotificationForKeys` or a
  poll while the popover is open).
- SF Symbols for the popover rows.
