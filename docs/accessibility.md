# Accessibility audit (M4)

Static audit of every view, read from the source. No VoiceOver run: the owner does that from the manual checklist. "Fix" is "this task" where the audit changed the code.

Rules (spec 6.7): every control has a label; sliders speak a value with a unit (`<n> kelvin`, `<n> percent`, `<n> lux`); focus order follows visual order; every action works from the keyboard; nothing is shown by colour alone.

Keyboard column: "yes" means a standard SwiftUI control (Tab with Full Keyboard Access, Space to press, arrows on sliders, steppers, pickers). Spoken strings come from `Sources/NachtlichtUI/SpokenValues.swift`, tested in `AccessibilityTextTests`.

## Menu bar icon (NachtlichtScene)

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Icon | Nachtlicht | Active / Disabled | yes (system menu bar) | none needed; icon differs and value carries the state |

## Popover (PopoverView)

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Recovery notice text | its text (names the backup file only if one was written) | - | n/a | none |
| Dismiss | Dismiss settings notice | - | yes | none |
| On/off switch (header) | Nachtlicht | on/off | yes | popover redesign: replaces the Enable / Disable menu's "Indefinitely" |
| Header line | text: the profile, "Off until 22:15", "Paused while <app> is in front" | - | n/a | none |
| Follow schedule switch | Follow schedule (was "Automatic") | on/off | yes | popover redesign |
| Paused line | text "Paused until 21:30" (else the next profile, e.g. "Night at 22:00") | - | n/a | popover redesign |
| Resume | Resume schedule | - | yes | none |
| Display row (menu) | Display to adjust | selected name | yes | popover redesign: a menu row instead of a picker |
| Colour temperature slider | Color temperature | "3400 kelvin, nominal" (was "3400 Kelvin, nominal") | yes (custom slider: arrow keys when focused; VoiceOver adjustable in twentieths) | this task |
| Brightness slider | Brightness | "37 percent" or "10 percent, floor-limited 25 percent" (was "37 %") | yes (as above) | this task |
| Deep red slider | Deep red | "37 percent" (was "37 %") | yes (as above) | this task |
| Save to <profile> | Save to <profile>, hint "Copies temperature, brightness and deep red into <profile>" ("…, deep red and the MagSafe LED into …" with the helper) | - | yes | popover redesign; MagSafe |
| Other lights heading | "Other lights", heading | - | n/a | new (MagSafe LED) |
| MagSafe LED switch (only with the helper) | MagSafe LED | on (lit) / off; dimmed while Nachtlicht is off, the state is still spoken | yes | new |
| Keyboard Light Settings… ↗ | "Keyboard light settings, opens System Settings" (the ↗ is hidden from VoiceOver) | - | yes | new |
| Turn off for (menu) | Turn off Nachtlicht for | - | yes | popover redesign (was "Disable Nachtlicht") |
| Settings | Open settings | - | yes (⌘,) | none |
| Quit | Quit Nachtlicht | - | yes (⌘Q) | none |
| Emergency shortcut unavailable | red text, says so in words | - | n/a | none (text cue present) |

Focus order follows the visual top-to-bottom order.

## Schedule tab

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Bedtime, Wake time, start time pickers | Bedtime, Wake time, "<profile> start time" | time | yes | none |
| Start anchor picker | "<profile> start anchor" | choice | yes | none |
| Offset stepper | "<profile> offset" | "-30 minutes" | yes | this task (shared helper, "1 minute") |
| Transition stepper | "<profile> transition" | "15 minutes" | yes | this task |
| Temperature slider | "<profile> temperature" | "3400 kelvin" (was "Temperature: 3400 K") | yes | this task |
| Brightness slider | "<profile> brightness" | "37 percent" (was "Brightness: 37 %") | yes | this task |
| Deep red slider | "<profile> deep red" | "37 percent" | yes | this task |
| Turn off MagSafe LED (only with the helper) | "<profile>: turn off MagSafe LED, charging continues" | on/off | yes | new |
| Use current settings | Use current settings, hint names the MagSafe LED with the helper | - | yes | MagSafe |
| Start caption | text, incl. "Skipped today" | - | n/a | none |
| Strip headline | "Today's schedule", heading | - | n/a | new |
| Today strip | "Today's schedule: Morning from 07:00, Day from 08:16, …" | - | n/a (one element) | new; the hour axis is hidden from VoiceOver |
| Strip sentence | text, e.g. "Now: Manual until 21:15. Schedule: Evening." | - | n/a | new |
| Resume schedule (strip) | "Resume schedule" | - | yes | new |
| Profile heading | "Evening", or "Evening · previewing" during a preview; heading | - | n/a | new |
| Preview banner | text "Previewing Night. Back to the current look in 4 s." | count updates each second; the draining bar is hidden from VoiceOver; "Previewing <profile>" is announced when it appears | n/a | new |
| Stop preview | "Stop preview" | - | yes | new |
| Edit footer | text explaining live edits and previews | - | n/a | none; keyboard slider changes behave the same |

## Location tab

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Latitude, Longitude fields | Latitude, Longitude | text | yes (Return applies) | none |
| Validation error | red text with the reason | - | n/a | none; not announced (open item 2) |
| Use current location | Use current location | - | yes | none |
| Clear | Clear location | - | yes | none |
| Lookup spinner | "Looking up location" (had none) | - | n/a | this task |
| Lookup error, sunrise caption | text | - | n/a | none |

## Displays tab

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Sync displays | Sync displays | on/off | yes | none |
| Row header | "<name>, uses <route>" or "<name> (not connected)" | - | n/a | none; offline state is in text, not only grey |
| Renderer picker | "<name> renderer" | choice | yes | none |
| Exclude toggle | "Exclude <name> from adjustments" | on/off | yes | none |
| Forget | "Forget <name>" | - | yes | none |

## Exceptions tab

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Remove (minus) | "Remove <app>" | - | yes | none |
| Add menu | Add an exception | - | yes | none |

## Ambient and Backlight tab

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Adapt toggle | Adapt brightness to room light | on/off | yes | none |
| Dark room slider | Dark room | "37 percent" | yes | this task (shared helper) |
| Bright room slider | Bright room | "37 percent" | yes | this task |
| Sensitivity slider | Sensitivity | "Full brightness at 300 lux" | yes | this task (shared helper) |
| Readout | "Now: 9 lux, brightness 62 percent" (was "Now: 9 lux → 62 %") | - | n/a | this task |
| Flicker toggle | Keep the backlight at a fixed level | on/off | yes | none |
| Backlight slider | Backlight level | "37 percent" | yes | this task |

## Shortcuts tab and recorder

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Recorder button | "<action> shortcut" | combo, or "Recording; press the new shortcut, or Escape to cancel" | start: Space; cancel: Esc (key monitor) | none |
| Clear | "Clear <action> shortcut" | - | yes | none |
| Rejection, conflict, failure | red/orange text with reason | announced on rejection and commit | n/a | none (text cue present) |
| Footer | now says Space also starts recording | - | n/a | this task |

## General tab

| Control | Label | Value spoken | Keyboard | Fix |
|---|---|---|---|---|
| Launch at login | Launch at login | on/off | yes | none |
| Manual changes last | Manual changes last | choice | yes | none |
| Safety floor slider | Safety floor | "20 percent" | yes | this task (shared helper) |
| Reset all settings | Reset all settings | - | yes (dialog: Return/Esc) | none |
| Login error, approval notes | text | - | n/a | none |

## Open items

1. Full keyboard access (Tab to every control) is a system setting. With it off, macOS skips buttons, pickers and sliders; nothing in the app can change that. The shortcut footer and the manual checklist should say so.
2. Location validation errors are red text under the fields; they are not announced. Posting an announcement needs a small change in `commit(force:)`; not built here.
3. Not verifiable without VoiceOver: focus order inside the popover and within each recorder row, and that Space starts the recorder (it is a plain `Button`). The owner checks these from the checklist.
