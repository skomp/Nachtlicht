# 0004: Ambient light adaptation and flicker-reduction mode

Status: accepted (M3b, Extended build only)

## Context
M3b adds two features that need private macOS interfaces: dimming with the room light, and a mode that holds the built-in backlight at a fixed level and dims through the gamma table. Both exist only in the Extended build (unsandboxed). The standard build gets nil providers: no UI, no timers, no private symbols.

## Provider design
- `NachtlichtCore` imports only Foundation. It defines `AmbientLightSource` and `BacklightControl` protocols and holds all decisions (`AmbientFilter`, `BacklightPinner`, `ambientFactor`, compensation). It is tested without hardware.
- `NachtlichtExtended` implements them: the lux sensor through IOHID, and the backlight through DisplayServices. Symbols are resolved by name at run time, so a missing symbol gives a nil provider instead of a crash. The standard executable does not link `NachtlichtExtended`; `strings` on the standard binary finds neither "DisplayServices" nor "IOHIDEventSystemClient".
- `AppModel` gets the providers as optional values. `hasAmbient` and `hasBacklight` decide whether the "Ambient & Backlight" tab shows.

## Ambient light
- The sensor is read every 1.5 s, only while ambient adaptation is on (about 0.27 ms a read).
- The reading goes through a moving average over ln(lux + 1) with a time constant of 8 s. The factor is published only when it moves by at least 0.04 and at least 10 s have passed since the last publish. A change of the user's limits republishes at once (Ruling R3). Why: a lamp or a passing shadow must not make the screen pump.
- Mapping: the factor is `darkFactor` (default 0.55) at 5 lux or less and `brightFactor` (default 1.0) at `brightLux` or more, linear in ln(lux + 1) between. Sensitivity is `brightLux`, 50 to 1000 lux (default 200). Measured room values were 2 to 150 lux indoors and 8 to 9 lux in a dark room.
- Bad readings: nil, NaN and negative readings are skipped or read as dark; a reading above 100 000 lux is clamped. The factor stays within the user's limits.
- The factor scales the brightness of whatever adjustment wins the priority list (ADR 0003). It has no effect when the result is identity. The safety floor is enforced in Core after the factor, so ambient adaptation never goes below it.

## Backlight pin
The pin is active only when all hold: flicker reduction is on, a backlight provider exists, the built-in display is online, and its effective adjustment is not nil (not disabled, not an exception, not excluded).

### Starting and leaving
- The provider needs only the DisplayServices symbols. Each call checks that the built-in display is online and can change brightness, so an app launched with the lid closed (external display only) still offers the mode, and it works once the lid opens.
- On start the app saves the user's level as `flicker.restoreLevel` (persisted, only while pinned) and fades the backlight to the fixed level over 1.0 s, 30 steps a second. The app does the fade because a set has none of its own.
- Leaving the pin sets the backlight back to `restoreLevel`. Disable, an exception, exclusion, the toggle and an unplugged display fade over 1.0 s. The emergency reset and quit restore it at once.
- After a crash or `kill -9`, the next launch finds a leftover `restoreLevel` and restores it.
- `restoreLevel` is captured only when the level is finite and above 0, and cleared only after a successful set.

### Watching the level
- The level is watched only while pinned. It uses the DisplayServices change notification (measured in the Step 0 probe), not polling. The callback runs on a background thread, hops to the main actor and feeds the level to the pinner (Ruling R1: each notification feeds the pinner, because it needs every single step). A key press gives one notification; auto-brightness gives about 60 a second.
- Ruling R8: the pinner gets the level the notification carries, `userInfo["value"]`. For a key press that is the key's target, while a read at that moment can be mid-glide (about 0.4 s) and would look like a smaller step. The callback reads it only if userInfo is a CFDictionary and the value a CFNumber (type IDs checked) and never touches the observer argument. Without a usable value the app reads the level.
- A one-shot settle check (0.55 s) is armed while the pinner has an open window and re-armed by every observation, including the check itself, so a window opened at the check still resolves. With the window closed no timer runs.
- Polling every 1.0 s is only a fallback when the notification symbol is missing.
- Why watching is allowed despite the anti-goal against polling: spec §6.4 requires the mode to handle brightness keys and auto-brightness. It runs only while the opt-in mode is on and the pin is active.
- Re-pin only after the level has been calm for 0.5 s. A set during the system glide after a key (about 0.4 s) would be overridden.

### Key or drift
- The decision uses the largest single step between consecutive observations in the settle window, not the total. A key press steps 1/16 (0.0625). Auto-brightness steps about 0.00005 per notification and can drift 12 % in total over 5 s, so a total would mistake it for a key.
- A largest step of 0.05 or more is a key press: it is adopted as the new fixed level and saved. Anything smaller is drift: it is re-pinned.
- Steps are measured from the previous observation (from the target only when there is none since the last retarget). After a re-pin the drifted level stays the previous observation, so seeing it again re-pins instead of being adopted.
- Brightness keys are adopted, not fought: fighting them would make the keys feel broken. The reference level moves by the same ratio, so the key has its normal visible effect.
- A settled level outside 0.1 to 1 is re-pinned, never adopted (Ruling R5). Around display sleep the panel can report 0, which would otherwise scale the saved user level down. So brightness keys cannot take the fixed level below 10 %.

### Auto-brightness
During a slow auto-brightness drift the settle window closes about every 0.5 s, because each notification moves the level by less than the 0.002 tolerance. So the level is re-pinned repeatedly while the drift goes on, not only once it settles. What stays visible is the step of up to 0.5 s between re-pins (the owner saw a re-pin within 0.2 s as invisible). The README recommends turning auto-brightness off while the backlight is held.

### Sleep and wake
- Watching pauses on sleep and display sleep. It resumes about 2 s after wake, because the system glide after wake overrides earlier sets, with a fresh pinner and a re-set to the pinned level.
- While asleep, pin start, the fade-out and the leftover restore are held, so a read of 0 or a mid-glide level is never captured. A disable during sleep fades back after wake.
- Deviation, accepted: a sleep without a wake leaves watching paused until the next wake. A quick re-sleep before the 2 s resume cancels the pending resume, so it never runs while asleep.

### Unreadable level
The built-in panel level can be unreadable (lid closed with an external display, a read failure). Then the user's saved level is never cleared and nothing is captured. It is restored when the panel can be read again. Ending a pin never clears `restoreLevel` without a successful set, otherwise the pinned level could later be saved as the user's.

## Backlight compensation
- Spec §6.4 says the mode reaches the target perceived brightness with the gamma table. While pinned, the built-in display's brightness is multiplied by `c = min(1, restoreLevel / currentBacklightLevel)`, after the ambient factor and before the floor. Other displays are not compensated.
- Assumption: light rises in proportion to the backlight level. This is unmeasured; the owner checks the result by eye (checklist items 52 and 53).
- `c` cannot exceed 1. If the fixed level is below the user's level, the screen is dimmer than before. The UI says so.
- In an app-driven fade, each step sets the backlight and then applies the matching `c` at once, so perceived brightness does not jump.
- When the pin ends because the adjustment becomes neutral (disable, an exception app, exclusion), the gamma would otherwise jump to identity at once while the backlight is still at the fixed level, and the screen would flash brighter for the 1 s fade (up to fixed / user level). So while a compensation below 1 is still set, the built-in display gets neutral colour at brightness `c`. The tint goes at once; the brightness follows the backlight down to the user's level.
- At very low brightness the safety floor limits the compensation, so the held screen can look a little brighter than before.

## Flicker is unmeasured
The mode makes no claim that the panel flickers or that a fixed level helps. Nobody measured it. The UI and the README say so. The mode exists so the owner can try it.

## Ruling M3b-1: config
- The config stays at `schemaVersion` 3. The new keys (`ambient`, `flicker`) are optional and default when absent. Older readers ignore unknown keys.
- The Extended app has its own config path (unsandboxed, bundle `io.github.skomp.nachtlicht.extended`: `~/Library/Application Support/Nachtlicht/config.json`), so it never shares a file with the sandboxed standard app.
- Ruling R7: this relies on the sandbox. A standard build made with `--no-sandbox` is also unsandboxed and uses the same path as the Extended app. They would then share one file, so settings (and a leftover `flicker.restoreLevel`) would be shared and could be overwritten by the other app. Do not run both flavours unsandboxed side by side.

## Consequences
- The pin depends on unmeasured private-API behaviour (notification payload, level after wake). The checklist covers lid, sleep and wake, `kill -9` and the emergency reset.
- The mode cannot stop the system from changing the level; it only puts it back, with a step of up to 0.5 s visible between re-pins.
