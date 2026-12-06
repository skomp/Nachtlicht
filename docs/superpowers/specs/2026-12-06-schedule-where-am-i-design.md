# Schedule: where am I, live edits, visible preview (short design)

Date: 2026-12-06. Approved by the owner ("b, and agree to the rest", "go ahead and build the rest").

**Intent.** Three problems found while testing 0.9.2:
1. Settings give no indication of where in the schedule the user is right now.
2. Editing the profile that is on screen showed a preview that ended after 6 s. The user expects the edit to change the screen directly. (In the reported case a popover change, a manual override, was in force, so the screen went back to it; the user could not see that.)
3. The owner's partner, an experienced experience designer: a preview is not marked as one, and nothing says it ends by itself.

**Goals.**
- A strip at the top of the Schedule tab: today 00:00–24:00 as one bar, each moment coloured as the screen's white would look then (the gains of the schedule's adjustment); fades are gradients; a line marks now; an hour axis. One sentence under it: the popover's status line; while a manual adjustment is in force also "Schedule: <profile>" and a "Resume schedule" button.
- Each profile section's header says its state today: "active now", "fading in", "fading out", from the schedule (the override does not change it).
- Editing the look of a profile that is on screen (the schedule's active profile or the one it is fading into, with Automatic on and nothing overriding it: no manual adjustment, not disabled, no exception app) changes the screen directly: no preview, no countdown. If a preview of another profile is running, it ends.
- Editing any other profile previews it as today, and the Schedule tab shows a banner while it runs: "Previewing <profile>. Back to the current look in N s." with a "Stop preview" button; the count goes down each second. The previewed section's header says "previewing".
- VoiceOver: the strip has a label listing today's starts; the banner is a text plus a button.

**Owner decisions.**
- With a manual adjustment in force, editing the active profile keeps the adjustment: the edit is previewed and the screen goes back to the manual look (option b).
- Days where a profile is skipped (e.g. Evening when sunset is after Night's start) stay as they are; the strip shows them as they happen.

**Non-goals.** f.lux's curve graph; showing tomorrow; per-display strips when sync is off.

**Approaches.**
- *Chosen:* sample `Schedule.target(at:)` every 5 minutes of the local day and draw the samples as gradient stops. It reuses the exact schedule rules (clamping, skipped profiles, cut fades, DST) without a second implementation.
- *Rejected:* drawing segments from `profileStarts` and transition lengths. It would re-implement the fade rules of ADR 0002 and could disagree with the screen.

**Left to the builder.** Layout details within the existing grouped form; colours come from `gains(for:floor:)`.
