# Schedule preview and tab order (short design)

Date: 2026-12-06. Approved by the owner ("it fits, go").

**Intent.** Editing a profile in Settings > Schedule gives no visual feedback unless that profile happens to be running, so a user cannot judge an Evening or Night profile during the day. A preview shows the edited profile's full look for a few seconds.

**Goals.**
- Moving one of a profile's three look sliders (temperature, brightness, deep red) shows that profile's complete adjustment on screen.
- The preview stays while the user keeps adjusting and ends 6 s after the last change. It fades in and out like the existing profile jumps (no flash).
- It shows on every display that is not excluded, with the safety floor and the current room-light factor applied, so it looks like the real thing.
- It shows even while Nachtlicht is disabled or an exception app is in front, then returns to the real state.
- The emergency reset, closing Settings and quitting end it at once. It is never saved; only the edited values are.
- Settings tab order: General, Schedule, Location, Displays, Ambient & Backlight, Exceptions, Shortcuts.

**Non-goals.** A preview button; previews for start time, offset or transition (they do not change the look); previews from the popover.

**Anti-goals.** The preview must never stick (left on after Settings closes, after a reset or after quit). It must not start or move the backlight pin. It must not change the popover's sliders or status.

**Approaches.**
- *Chosen:* a runtime-only `preview` field in `AppState` (like `frontmostBundleID`), read only by `effectiveGains`, so the pin rule, the popover and the status keep reading the real state. `AppModel` owns a 6 s one-shot timer on its existing `TimerScheduler`.
- *Rejected:* applying the profile to the output directly from the view. It bypasses the safety floor and the jump animation.
- *Rejected:* a temporary saved override. It would be written to disk and shown in the popover.

**Left to the builder.** Timer re-arm mechanics and test layout (see the plan).
