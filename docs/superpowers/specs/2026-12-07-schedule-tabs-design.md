# Schedule tabs and "save the current look" (design)

Date: 2026-12-07. Piece 1 of 3 toward skomp/Nachtlicht#3 (piece 2: keyboard
backlight per profile; piece 3: MagSafe LED). Mockups were shown in the
browser; the owner's choices are recorded below.

## Intent

Settings > Schedule stacks four profile cards under the strip. The keyboard
controls of piece 2 would make that list much longer. The owner wants the
phases in tabs, and a way to keep a look found by hand (a manual override)
as a phase's settings, from Settings and from the popover.

## Goals

1. **Tabs.** Settings > Schedule shows, top to bottom: "Today's schedule"
   (strip and "Now: …" sentence, unchanged), Bedtime and Wake time
   (unchanged), then **one bordered panel with a tab control on its top
   edge**: Morning | Day | Evening | Night. The panel shows the selected
   phase's rows, which are today's rows unchanged: Starts at, Offset,
   "Starts at 19:00", Transition, Temperature, Brightness, Deep red, and
   "Skipped today (…)" where it applies.
2. **Affordance.** The tab control and the panel read as one object (the
   owner rejected loose segmented buttons above the content). Each tab
   carries a marker for "on screen now"; where the control allows, also the
   phase's strip colour as a small swatch.
3. **"Use current settings" in each tab.** The last row of the panel says
   "On screen now: 2200 K · 60 % · 5 %" and has a **Use current settings**
   button. It copies temperature, brightness and deep red into the selected
   phase. It never copies start, offset or transition.
4. **"Save to <phase>" in the popover.** Under the Deep red fader, above the
   divider: "Keep these values?" and a **Save to Evening** button (the phase
   name varies). Same grey bordered style as Disable and Settings…, **not
   blue** (owner, 2026-12-07). It appears only while the popover status is an override (the same
   condition as "Resume schedule", so not while disabled or an exception app
   is in front) and its values differ from that phase. Otherwise the popover
   looks exactly as today. *Builder-check call for the exact condition.*

## Rules

- **Which phase is "now".** Inside a fade, the phase being faded into
  (`ScheduleTarget.transitioningTo`); otherwise the active phase
  (`activeProfile`). The popover button saves to it, the "now" marker sits on
  it, and Settings opens on its tab.
  Why the incoming phase (owner agreed): someone tuning during "Day →
  Evening" reacts to how the evening comes on; Day is ending and saving into
  it would only show the next morning. This matches the existing override
  rule, where "until the next profile" means until the incoming phase's fade
  has finished.
- **What "current settings" means.** The values the popover's faders show:
  the active override, or the manual values in Manual mode, or the schedule's
  value. Never the result after the ambient-light factor or the safety floor,
  otherwise a phase would learn tonight's room light. With "Sync displays"
  off: the display selected in the popover, and its own override.
- **Ending the override after a save.**
  - Saving into the phase that is "now" while it is **not** fading ends the
    override at once: the screen already shows those values.
  - Saving into the "now" phase **during its fade** keeps the override
    until that fade ends (its `expiresAt` becomes the earlier of its current
    value and the fade's end). Mid-fade the screen shows a blend; ending the
    override at once would jump to "previous phase blended with the new
    values". After the fade, the phase equals the saved values, so the
    handover is seamless.
  - Saving into any other phase (only possible from Settings) leaves the
    override alone.
  - With sync off, the override that supplies the selected display's values
    is the one affected: its own override, else the global one (a global
    override can outlive the switch to sync off). *Builder-check call.*
  - Other displays that follow the schedule change to the new phase values
    with the existing profile-jump animation (no flash). A phase belongs to
    every display; that is what a save means. *Builder-check call.*
- **Manual mode** (Automatic off): the Settings button copies `config.manual`
  into the selected phase. The popover button never appears in Manual mode
  (there is no phase to save to).
- **Enabled state.** The Settings button is enabled only while there is a
  hand-made look to keep: an override is the popover status, or Automatic is
  off (Manual mode). With Automatic on and no override it is disabled: the
  screen then shows the schedule itself, and copying it would copy between
  phases (a non-goal) or, mid-fade, copy a blend into the incoming phase and
  make the screen jump (an anti-goal). Owner decision after the builder
  check, 2026-12-07. It is also disabled when the values already equal the
  selected phase's; the popover button is hidden in both cases.
- **No confirmation, no undo.** Both actions only change three fader values
  that the user can move back. Config is saved as for any slider change.
- **Previews.** Unchanged: moving a fader on a tab that is not "now" previews
  that phase with the countdown banner (spec 2026-12-06-schedule-preview).
  The copy itself does not start a preview: for the "now" phase the screen
  already shows the values; for another phase the user can move a fader to
  see it.

## Non-goals

- Keyboard and MagSafe controls (pieces 2 and 3). The panel only has to leave
  room for one more row group under Deep red.
- Copying start, offset or transition; copying between phases.
- Any change to the popover besides the one conditional row.

## Anti-goals

- The popover must not get busier when no override runs.
- The tab control must not look detached from the panel it controls.
- A save must never make the screen jump.

## Approaches

- **First choice, measured and dropped: SwiftUI `TabView`** inside the
  Schedule form. In the real app on macOS 26 (owner's screenshot,
  2026-12-07) a `TabView` inside a `Section` of the grouped `Form` draws
  **no tab bar at all**, only the selected tab's content. Moving it out of
  the form would mean rebuilding the page's scrolling. (Renders made with
  `ImageRenderer` are no evidence either way: it does not draw AppKit-backed
  controls such as tab views and segmented controls.)
- **Chosen: the native segmented control** (`Picker`, `.segmented`) as the
  `header:` of the phase card's `Section`, centred and offset down by 18 pt
  so it sits on the card's top edge like a tab view's control; the first row
  gets the same top padding. It is a real macOS control, readable in light
  and dark mode, stays inside the form, and the rows keep the grouped
  full-width layout. The overlap was tuned with the owner (12 pt touched the
  edge only).
- The control shows text only, so the "now" marker is text ("Evening · now")
  and there is no colour swatch.
- **Rejected: the strip as the tab bar** (click a segment). Segments change
  width with the seasons and a skipped phase has none.
- **Rejected: folder tabs, and a phase list beside the editor.** Less native;
  the list narrows the faders.

## Decided by the owner

- Tabs on the panel edge, native look (option 1); realised as a segmented
  control after the TabView finding above.
- "Use current settings" in each tab and a single popover button.
- The popover button goes under the faders (option B), grey, not blue.
- The Settings button works only with an override or in Manual mode.
- Mid-fade, the incoming phase is the save target.

## Left to the builder

- How `AppState` exposes the save (an action such as
  `.saveCurrentToProfile(ProfileKind)`) and the "values differ" check
  (compare `kelvin`, `brightness`, `deepRed` of `DisplayAdjustment`).
- The end of the current fade: `ScheduleTarget` exposes the next profile's
  fade end, not the current one; add a field or compute it in `Schedule`.
- The tab selection state (not saved between launches).
- README: update the Schedule section and the screenshots
  (`docs/images/settings-schedule.png`, `schedule-profile.png`); the
  owner takes screenshots.
