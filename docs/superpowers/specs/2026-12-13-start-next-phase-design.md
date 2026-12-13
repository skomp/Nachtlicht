# Start the next phase now (design)

Date: 2026-12-13. Mockup:
`.superpowers/brainstorm/62686-1797140486/content/start-next-phase.html`.

## Intent (owner)

"I often wake up earlier and would like to start the transition to the next
phase on demand." The owner wakes before the wake time, and the screen still
shows Night. One click must start the normal fade into the next phase, without
dragging sliders.

## Goals

1. The popover's Follow schedule card offers **"Start now"** next to its
   second line ("Morning at 07:00"). It is shown only in automatic mode, while
   no override and no early start runs.
2. A click starts the fade from the look on screen now into the **next
   phase** (`target.nextProfile`). The fade takes **the next phase's own
   transition time** `T_next` (owner, 2026-12-13): with the defaults, Morning
   fades in over 30 min. The fade is not stretched to the phase's scheduled
   start.
3. After the fade, the next phase's look **holds** until the end of that
   phase's normal fade (`target.nextTransitionEnd`, as for a slider override,
   ADR 0002 rule 8). There the schedule shows the same look, so the hand-over
   does not change the screen.
   Example, defaults: click 05:30 → fade until 06:00 → Morning holds → the
   early start ends at 07:30.
4. The other phases keep their times. Bedtime and wake are not changed.
5. While the early start runs, the header shows `Night → Morning` during the
   fade and `Morning` after it, and the card's second line shows
   **"Morning started early"** in orange with **Resume**. Resume ends it at
   once (back to the schedule's look, as Resume does for an override).
6. The MagSafe LED follows the phase that is started early, with the rule
   that exists for scheduled fades: into a phase that turns it off, off at
   the start of the fade; out of one, back to macOS at the end of the fade.
7. A new shortcut action **"Start next phase"** in Settings > Shortcuts,
   unbound by default. While an early start runs, it does nothing.
8. Any phase can start early, not only Morning (for example Night on a tired
   evening). The button says only "Start now"; the line before it names
   the phase.

## Non-goals

- No learning or shifting of the wake time.
- No instant jump: the fade is always used. A phase with transition 0 is a
  step, as in the schedule.
- No per-display early start. It is global, as the schedule is.

## Rules

- **Sliders during an early start:** a slider edit turns it into a normal
  override, created from the look on screen at that moment, with the
  override's normal expiry policy. The fade stops there. ("Paused until …")
- **Save to <phase>** is not offered for an early start: its look is the
  phase's own look, or a fade towards it.
- **Turn off / exception app / preview** beat it as they beat an override.
  Its clock keeps running while Nachtlicht is off.
- **Manual mode** (Follow schedule off) clears it, as it clears overrides.
- It is saved in the config, so it survives a quit or a restart in the
  morning. An expired one is dropped when it is read, as overrides are.
- **Sync off with a display selected:** a display's own override still beats
  it on that display.

## Approaches

1. **A timed fade state, separate from the override (chosen).** A new saved
   value: phase, start look, start time, fade end, expiry. Its look at `t` is
   `interpolate(from, phase, (t − start)/T)`, then the phase's look. The
   evaluation loop asks again every 15 s during the fade, as for schedule
   fades.
2. *A fixed override with the next phase's look.* Exists today in effect;
   rejected because it jumps and the owner asked for a transition.
3. *Move the wake time (or the next anchor) for today.* Rejected: it also
   moves every phase anchored to wake, and the fade would start at an
   arbitrary point of a recomputed timeline.

## Left to the builder

- The type's name and where its fields live in `NachtlichtConfig`, and the
  config migration (a missing key reads as none).
- Status representation (a new `AppStatus` case, or the override case with a
  flag) as long as the popover lines above come out.
- ADR 0002 gets an addendum describing rules 2, 3 and the expiry.
- Docs: README feature list, `docs/manual-test-plan.md` gets a session for
  the early start (click before wake; Resume; slider during the fade; quit
  and relaunch during the hold; LED with the Extended build).
