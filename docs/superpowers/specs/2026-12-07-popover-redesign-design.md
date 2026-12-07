# Popover redesign (design — DRAFT, still being brainstormed)

Date: 2026-12-07. Status: decisions so far; not approved for building.
Mockups: `.superpowers/brainstorm/94974-1796659326/content/popover-app.html`
(option A), `popover-save.html`, `popover-lights.html`.

## Intent (owner, 2026-12-07)

"We are not building a menubar menu, we are building an application." The
popover should look like part of macOS: "the more it looks like mac os, the
more the affordance for the actions is given." The big grey buttons waste
space. Keyboard and MagSafe controls (skomp/Nachtlicht#3) must fit without
overloading it.

## Decided

- **Control Center style** (mockup "The popover as a small app", option A):
  - header with the app name and an on/off switch, like Control Center's
    Wi-Fi module, and a status line under it ("Day → Evening · Manual until
    21:30")
  - Automatic as a switch row
  - section "Screen": thick Control Center sliders with an icon inside and
    the value at the right end, for temperature, brightness and deep red
  - "Save to <phase>" during an override (rules: spec
    `2026-12-07-schedule-tabs-design.md`, goal 4 and "Rules")
  - section "Other lights" (Extended only): keyboard slider, MagSafe LED
    switch
  - Disable ›, Settings… ⌘, and Quit Nachtlicht ⌘Q as menu rows with
    shortcuts, no buttons
- Rejected: tabs in the popover (hides state, height jumps); a folded "Other
  lights" section (the bedtime control is one click away); menu style with
  thin faders (taller, less native).
- The popover "Save to <phase>" button was first decided as a grey button
  under the faders; in the Control Center layout it becomes a row in the
  Screen section. To confirm.

## Open

- What the header switch does, next to "Disable ›".
- Where the existing conditional rows go: display picker (sync off, more
  than one display), "Changes apply when enabled", the config recovery
  notice, "Emergency shortcut unavailable".
- Whether the keyboard slider stays in the popover (earlier recommendation:
  keys and Control Center already control it).
