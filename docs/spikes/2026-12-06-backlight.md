# Spike: built-in backlight control (2026-12-06)

Measured on the owner's MacBook Air M5 (Mac17,4, macOS 27.2), with the owner at the machine. The throwaway program used the private `DisplayServices` framework through `dlopen`/`dlsym` and was not added to the repo.

## API

- These symbols exist and work for the built-in display (`CGDisplayIsBuiltin`):
  - `DisplayServicesGetBrightness(CGDirectDisplayID, float *) -> int32`
  - `DisplayServicesSetBrightness(CGDirectDisplayID, float) -> int32`
  - `DisplayServicesCanChangeBrightness(CGDirectDisplayID) -> bool`
- The level is a float from 0 to 1. A set returns 0, and an immediate read returns the new value.
- A set **changes the real backlight**. The owner saw 0.577 → 0.40 get darker. They did not notice a step of 0.737 → 0.850.
- A set has no fade of its own. Any fade must be done by the app.

## Brightness keys

- One key press moves the level by 1/16 (0.0625). macOS glides there over about 0.4 s, and our polling saw the intermediate values (0.850 → 0.750 → 0.688).
- A set issued **while that glide is running is overridden**. The re-pin read back the key's value, and the level stayed there until the next set more than 10 s later.
- A key press is visible to a 0.2 s poll at once.

## Auto-brightness (on, on this Mac)

- Covering the sensor near the camera made macOS lower the level about 4 s later, by about 0.4 % (0.850 → 0.846). Uncovering raised it about 2 s later (→ 0.857).
- A re-pin within 0.2 s worked every time, and the owner saw nothing.

## Consequences for the flicker-reduction mode

- Fixed level ("pin"):
  - Treat a change of at least about one key step (≥ 0.05) as the user's choice: adopt it as the new fixed level. The gamma compensation ratio (the user's level divided by the fixed level) is kept; see ADR 0004.
  - Treat smaller changes as auto-brightness drift and re-pin.
  - Re-pin only after the level has been stable for about 0.5 s, so the system glide never wins.
- Entering and leaving the mode fades the backlight over about 1 s, done by the app.
- Detecting changes: superseded by the notification probe below. A change notification exists, so the app watches it while the pin is active and polls (every 1.0 s) only if the symbol is missing; see "Backlight change notification" and ADR 0004.
- Still unverified: whether the panel uses PWM at all, and how large automatic changes behave in a big lighting change.

## Ambient light sensor (read-only probe, same day)

- `IOHIDEventSystemClientCreate`, matched with `PrimaryUsagePage` 0xFF00 and `PrimaryUsage` 4, finds one service. All symbols come from `IOKit` through `dlsym`.
- `IOHIDServiceClientCopyEvent(service, 12, 0, 0)` returns the event. `IOHIDEventGetFloatValue(event, 12 << 16)` gives the lux value.
- Readings: 8–9 lux in the owner's dark room at night. One read costs about 0.27 ms. The binary ran unsandboxed; the Extended build is unsandboxed by design.

## Backlight change notification (read-only probe, same day)

- `DisplayServicesRegisterForBrightnessChangeNotifications(CGDirectDisplayID display, void *observer, CFNotificationCallback callback) -> int32` exists and returns 0. The disassembly shows three arguments passed on to `DisplayServicesAddNotification`; `DisplayServicesUnregisterForBrightnessChangeNotifications` also exists. The probe passed the display ID as the observer.
- The callback runs on a **background thread**. The name is `DisplayServicesBrightness`, and `userInfo["value"]` holds the new level as a number.
- A brightness key press gives **one** notification carrying the key's target level (0.388 → 0.3125, then 0.3125 → 0.375).
- Auto-brightness gives a **stream** of about 60 notifications per second, each a step of about 0.00005. Covering the sensor this time moved the level from 0.375 to 0.331 (−12 %) over about 5 s, much more than the 0.4 % seen earlier; uncovering moved it back up over about 3.5 s.
- Consequences:
  - No polling is needed: watch the notification while the pin is active.
  - Tell a key press from auto-brightness by the size of a **single** step between consecutive observations, not by the total change: auto-brightness can drift by close to a key step in total.
  - With auto-brightness on, a large drift is visible for a few seconds before the re-pin. The docs recommend turning auto-brightness off while using the mode.
