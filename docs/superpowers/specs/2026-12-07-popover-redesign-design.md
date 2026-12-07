# Popover redesign in Control Center style (design)

Date: 2026-12-07. Piece toward skomp/Nachtlicht#3: the popover must hold the
keyboard and MagSafe controls (pieces 2 and 3) without overloading it.
Mockups (`.superpowers/brainstorm/94974-1796659326/content/`):
`popover-app.html` (option A), `popover-cc-v2.html` (three states),
`popover-schedule-row.html` (option A), `popover-final.html` (complete).

## Intent (owner, 2026-12-07)

"We are not building a menubar menu, we are building an application." The
popover should look like part of macOS: "the more it looks like mac os, the
more the affordance for the actions is given." The big grey buttons waste
space; the owner's examples (Amphetamine, the Wi-Fi module) use menu rows.
The popover must not get overwhelming.

## Goals: the layout, top to bottom

1. **Header:** "Nachtlicht" in bold and an on/off **switch** (like Control
   Center's Wi-Fi module). Off = disabled indefinitely; on = enabled. Under
   it the status line: the phase ("Night", "Day → Evening") or, when off,
   "Off until 22:15" / "Off".
2. **Config notice** (only after a config that could not be read): a yellow
   box under the header with today's text and **Dismiss**.
3. **"Follow schedule"** switch row (renamed from "Automatic" everywhere in
   the app; Settings > General has no such toggle, and the Displays tab's
   renderer choice "Automatic" is a different thing and stays). During an override the row's card
   shows a second line: "Paused until 21:30" and a grey
   **Resume** pill (today's "Resume schedule"). **The second line is always
   there** (owner, after testing the build): without an override it names the
   next profile ("Night at 22:00"), with the schedule off "The sliders stay as
   you set them". Its height is fixed, so the sliders below never move when an
   override starts in the middle of a drag. Anything that appears or
   disappears goes below the sliders.
4. **Section "Screen":**
   - With Sync off and more than one display online: a **Display ›** row that
     picks the display the sliders edit (today's picker).
   - Three **Control Center sliders**: thick capsule, icon inside at the
     left, value inside at the right: temperature ("3.300 K"), brightness
     ("75 %"), deep red ("Deep red 6 %").
   - During an override whose values differ from the "now" phase: "Keep these
     values?" and a grey **Save to <phase>** pill (rules: spec
     `2026-12-07-schedule-tabs-design.md`, goal 4, "Rules"; the core event
     `.saveCurrentToProfile` exists on `main`).
5. **Section "Other lights"** (Extended build only, hidden while off):
   keyboard slider (piece 2) and **MagSafe LED** switch (piece 3). Until
   those pieces land, the section is absent.
6. **Menu rows:** **Turn off for ›** (15 minutes, 1 hour, Until tomorrow;
   "Indefinitely" is the header switch), **Settings… ⌘,**, separator,
   **Quit Nachtlicht ⌘Q**. Rows highlight on hover like menu items.
7. **Bottom:** "⚠︎ Emergency shortcut unavailable" when it applies.

While off: the sliders stay usable but dimmed, and the section heading reads
"Screen · changes apply when on" (today's "Changes apply when enabled").

## Rules

- Same behaviour as today for every control; this is a redesign of the
  look and the grouping, not of the model. Moving a slider while following
  the schedule still makes an override; Resume still ends it.
- All buttons are grey (the owner rejected a blue button). The only blue is
  the switches' "on" state. The slider fill is white, as in Control Center and
  the mockup.
- Accessibility: each slider keeps today's spoken values (`SpokenValues`),
  adjustable with the arrow keys; switches are toggles; rows are buttons.

## Non-goals

- Keyboard and MagSafe behaviour (pieces 2 and 3); only their place.
- Any model change besides the rename.
- The Settings window keeps standard System Settings sliders (owner, after a
  side-by-side; macOS makes the same split).

## Anti-goals

- No popover tabs; no folded sections (rejected with mockups).
- The popover must not grow when no override runs.

## Approaches

- **Chosen: SwiftUI in today's `MenuBarExtra(.window)`**, with three small
  components: a Control Center slider, switch rows (system switch toggle) and
  menu rows (button with hover highlight and the shortcut at the right);
  "Turn off for ›" is a SwiftUI `Menu` styled as a row. Control Center itself
  is a custom window, not a menu. My call (the owner was shown both).
- **Rejected: an AppKit `NSMenu` with hosted slider views.** Native rows and
  keyboard navigation, but sliders inside menu items are fiddly, the menu
  closes on every click, a live status line is awkward, and it is a rewrite.

## Decided by the owner

- Control Center style, not menu style; no tabs, no folding.
- The three states (override, off, rare rows) as mocked.
- "Follow schedule" with Resume inside its row (option A).
- Grey pills, not blue.

## Left to the builder

- The component APIs and the exact sizes (match Control Center by eye).
- Hover and keyboard focus for rows.
- README text and screenshots (the owner retakes screenshots).
