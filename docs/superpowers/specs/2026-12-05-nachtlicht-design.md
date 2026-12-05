# Nachtlicht — Design

Date: 2026-12-05 · Status: approved 2026-12-05

## 1. Intent

Nachtlicht is a small, native macOS menu bar utility that warms and dims the
display. It must let the owner uninstall f.lux and get the advanced controls
that make Sundown attractive (deep red, dimming below the backlight floor,
profile schedules) without a subscription, account, or network service.

It is a personal tool first, with an option to publish it as open source and
to ship a reduced version through the Mac App Store.

Success: the owner uses it every day instead of f.lux, and it behaves like a
quiet, reliable system utility, not a platform.

## 2. Goals, non-goals, anti-goals

**Goals:** everything in the product brief (`docs/product-brief.md`, sections
"Product requirements" 1–8 and "Non-functional requirements"), delivered along
the brief's milestones M0–M4. The brief stays the requirements source; this
document records how. Milestones, as in the brief:

- **M0 Feasibility** — spike done (§3); remaining: record results as an ADR.
- **M1 Core app** — manual temperature, software brightness, deep red,
  persistence, temporary disable, emergency reset. Standard flavour, built-in
  display. The packaging script supports both flavours from M1, but the
  Extended module stays empty until M3.
- **M2 Automation** — profiles, sunrise/sunset, smooth transitions, override
  expiry, sleep/wake and re-apply handling, launch at login.
- **M3 Advanced** — multiple displays, app exceptions, ambient light, flicker
  reduction (both Extended), keyboard shortcuts.
- **M4 Hardening & distribution** — performance measurements, compatibility,
  recovery, accessibility review, packaging, install docs, license.

**Non-goals (for now):** Intel Macs; macOS before 26; physical colour
calibration (Kelvin values are nominal); correct HDR/EDR tone mapping on HDR
displays (best effort, documented); controlling hardware brightness of
external monitors via DDC; per-website rules.

**Anti-goals — the app fails even if it "works" when:**
- the user is left with a screen they can't practically recover;
- it polls or renders continuously while settings are stable;
- it makes any network request, collects telemetry, or needs an account;
- a failure in an optional feature (sensor, backlight, one display) takes down
  the core.

## 3. Constraints and verified platform facts

Target: MacBook Air M5 (Mac17,4), built-in Liquid Retina (SDR) display. The
machine runs **macOS 27.2** (the brief said Tahoe 26; minimum deployment target
is macOS 26). Toolchain: Xcode 27.2, Swift 6.4, Swift 6 language mode.

Results of the M0 spike on that machine (2026-12-05, throwaway code, not kept):

| Question | Result |
|---|---|
| `CGSetDisplayTransferByTable` changes the visible output | **Yes** — warm, candle, pure red (G=B=0), dimming. Capacity 1024 entries. |
| Table dimming goes below the backlight floor | Yes |
| Black overlay window + gamma table together | Works |
| Process killed with SIGKILL while red | **macOS restores the display automatically** |
| Ambient light sensor readable | Yes, via private `IOHIDEventSystemClient` (usage page 0xFF00, usage 4, event type 12). Responds within ~1 s, 2 → 147 lux. |
| Gamma tables inside App Sandbox (signed .app with `app-sandbox`) | **Yes**, same visible result |
| Linear table scaling to 30 % | Looked much darker than 30 % — scaling encoded values scales light by ≈ s^2.2. Brightness must be mapped perceptually (§6.1). |

Known platform risk (Apple forum threads 819331, 795074): on M5 Pro, M5 Max and
MacBook Neo, gamma calls return success and read back correctly but have no
visible effect (open bug FB22273730, still present in 27.2.1). Readback
therefore cannot detect the failure. Other reports: gamma tables reset on
login, display connect/disconnect, and reference-mode changes; on XDR panels in
EDR mode the table scales the whole EDR range.

## 4. Approaches considered

**Build structure** (owner chose **A**):

- **A. Pure Swift package + packaging script (chosen).** Logic in library
  targets with `swift test`; two executable products; a script assembles,
  signs and (optionally) sandboxes the `.app`. Fully command-line, no
  `.xcodeproj` to corrupt or merge. Cost: weaker SwiftUI previews; App Store
  submission must be scripted.
- B. Xcode project with two app targets + local package. Standard App Store
  path, but the project file is fragile to edit and merge.
- C. Generated project (XcodeGen/Tuist). Adds an external tool against the
  "minimal dependencies" constraint.

A thin Xcode project can wrap the package later without code changes.

**Display manipulation:** gamma/transfer tables (chosen, primary) — the only
documented route that can suppress individual channels and dim below the
backlight floor; verified on target. Overlay windows (fallback) — dimming and
tint only, cannot remove blue/green, but work on displays that ignore gamma.
Private ColorSync/CoreDisplay routes — not used.

**Private APIs** (owner decision): allowed for optional features only (ambient
light sensor, built-in backlight control), isolated so that a second build
contains none of them (§5).

## 5. Build flavours (owner decision)

Two apps from one package:

| | **Nachtlicht** | **Nachtlicht Extended** |
|---|---|---|
| Private APIs | none — the private module is not linked | `NachtlichtExtended` module linked |
| Sandbox | yes (App Store-ready) | builder's call; unsandboxed is acceptable |
| Ambient light adaptation | hidden | available |
| Flicker-reduction mode | hidden | available |

The core defines small protocols (`AmbientLightSource`, `BacklightControl`).
Only the Extended executable provides implementations; the standard executable
passes `nil`, and the UI hides features whose provider is absent. The Extended
implementations resolve private symbols at runtime (`dlopen`/`dlsym`), so a
missing or changed symbol turns the feature off instead of preventing launch.

## 6. Design

### 6.1 Colour and brightness model (pure, fully unit-tested)

A display's applied state is `DisplayAdjustment { kelvin, deepRed: 0…1,
brightness: 0…1 }` → channel multipliers `(r, g, b)` and a luminance factor.

- **Kelvin → RGB:** compute from Planck's law integrated against the CIE 1931
  colour-matching functions (public data), converted to linear sRGB and
  normalised so 6500 K ≈ (1, 1, 1) and the largest channel is 1. Range
  6500 K → 1000 K physically; **1000 K → 500 K is a nominal extrapolation**
  that fades green toward 0. The UI labels values as nominal (no claim of
  calibration). Do not copy GPL tables (e.g. Redshift's).
- **Deep red:** blends the multipliers toward (1, 0, 0) by `deepRed`. A
  separate control from Kelvin, so profiles and transitions can fade into red.
- **Brightness:** the user value is perceived *light*; the table is scaled by
  `brightness^(1/2.2)` so 30 % looks like ~30 %.
- **Table composition:** the base table is the display's ColorSync table read
  after `CGDisplayRestoreColorSyncSettings()` (preserves calibrated profiles).
  Output entry = base entry × channel multiplier × brightness scale.
- **Safety floor:** the effective luminance (brightness × luminance of the
  channel mix) never goes below a floor (default 3 %, user-adjustable, hard
  minimum 1 %). Enforced in the pure model, so no UI path can bypass it.
- Temperature interpolation happens in mired space (1e6/K), which steps more
  evenly to the eye than Kelvin.

### 6.2 Scheduling (pure, fully unit-tested)

- **Profiles:** Morning, Day, Evening, Night. Each has `kelvin`, `deepRed`,
  `brightness`.
- **Bedtime / wake time** are two times the user enters in settings (builder's
  call; no Sleep Focus or Health integration).
- **Anchors:** each profile starts at an anchor, which is one of: sunrise/sunset
  ± offset, fixed clock time, bedtime ± offset, wake time ± offset. Each anchor
  has a transition duration; the transition *starts* at the anchor, as in
  f.lux (owner decision 2026-12-05: warming begins at sunset and is complete
  one transition later). Default Day starts at sunrise, Evening at sunset.
- **Solar:** NOAA sunrise/sunset algorithm, local. Polar day/night falls back to
  fixed times. Location: manual coordinates (default, no permission) or a
  one-shot "Use current location" via Core Location.
- **Core function:** `target(at: Date, config, location, timeZone) →
  (adjustment, activeProfile, nextChangeDate)`. Deterministic; clock, calendar
  and time zone are injected. `nextChangeDate` lets the app schedule exactly one
  timer instead of polling.
- **Overrides & exceptions state machine** (pure): priority, highest first —
  1. Emergency reset / Disabled (global pause, optionally until a time),
  2. App exception (frontmost app's bundle ID is in the list),
  3. Manual override (slider values, expiring: at next profile change, after a
     duration, or never),
  4. Schedule.
  When a higher state ends, the next lower one applies with a short animated
  transition.
- **Ambient factor** (Extended only): multiplies brightness within user limits;
  input smoothed (EMA on log-lux), with hysteresis and a minimum interval
  between changes so it doesn't oscillate. Can be switched off independently.

### 6.3 Displays

- **Discovery:** `CGGetOnlineDisplayList` + `CGDisplayRegisterReconfigurationCallback`.
  Stable key: `CGDisplayCreateUUIDFromDisplayID`, with vendor/model/serial
  as a secondary match.
- **Renderer protocol** with two implementations:
  - `GammaTableRenderer` (default);
  - `OverlayRenderer`: a borderless window per screen, ignores mouse events,
    joins all Spaces and full-screen apps, `sharingType = .none` so it is not
    captured; dims and tints only.
  Chosen per display automatically (capacity 0 or a set error → overlay), with
  a per-display manual override ("Use overlay"). This is needed because the
  M5 Pro/Max bug can't be detected.
- **Re-apply** the current state on: display reconfiguration, wake
  (`NSWorkspace` wake notifications), session became active (unlock, user
  switch), ColorSync profile changes, and system clock/time-zone/day change.
  If manual checks (M2) show resets with no notification, add a low-frequency
  readback comparison (≤ once per minute, measured cost) — not by default.
- **Multiple displays (owner decision: shared schedule):** profiles and the
  schedule are global. "Sync displays" is on by default. When off, the popover's
  display picker selects which display the sliders override, and each display
  keeps its own manual override. Per display: renderer choice and "exclude
  from adjustments".
- **Transitions:** slider drags apply immediately. Animated changes (toggles,
  pause ending) last ~0.5–1 s at display refresh, then stop. Schedule
  transitions step when the change is below a visible threshold (on the order
  of 10–30 s apart); a timer then waits for the next step or for
  `nextChangeDate`. No timer runs when nothing is changing.

### 6.4 Extended features

- **Ambient light sensor** — as found in the spike; polled only while ambient
  adaptation is on (sensor reads are pull-based, ~1–2 s interval; measure the
  cost).
- **Flicker-reduction mode** — pins the built-in backlight (private
  DisplayServices) at a user-set level and reaches the target perceived
  brightness with the gamma table. Must handle the user pressing the brightness
  keys and macOS auto-brightness fighting the pinned level; the builder
  investigates and documents the chosen behaviour. Whether the M5 Air panel
  uses PWM at all is **unverified**; the mode is offered without claims, and
  the docs explain that.

### 6.4a Coexistence with Night Shift, True Tone and f.lux (builder's call)

Night Shift and True Tone act in a different stage and stack with the gamma
table. Nachtlicht does not control them (that would need private
CoreBrightness). The first-run screen and the docs advise turning Night Shift
off; True Tone may stay on. f.lux writes the same gamma tables, so the two
fight. The docs say to quit f.lux; no conflict detection is built.

### 6.5 Safety and recovery

1. macOS restores gamma on process death (verified), so crashes and force quits
   are covered for gamma; overlay windows die with the process.
2. The pure model's luminance floor prevents an unusable screen.
3. A global emergency-reset hotkey restores ColorSync settings and enters
   "Disabled". It is registered at launch, before any adjustment is applied.
4. Normal quit, logout and `SIGTERM` restore.
5. The popover's "Disable" control is always visible.
6. Holding ⇧ while launching starts in Disabled mode (protection against a bad
   saved state).

### 6.6 App shell, UI and persistence

- `LSUIElement` agent app; SwiftUI `MenuBarExtra` (window style) plus a
  Settings window; AppKit where SwiftUI can't do it.
- **Popover:** temperature slider (nominal K), brightness slider (%), deep red
  toggle, status line (current profile, Auto/Manual, override expiry), Disable
  menu (15 min / 1 h / until tomorrow / indefinitely), display picker (only
  with >1 display and sync off), Settings…, Quit.
- **Settings tabs:** Schedule & Profiles, Location, Displays, Exceptions,
  Shortcuts, Ambient & Backlight (Extended only), General (launch at login,
  safety floor, reset), About.
- **Accessibility:** every control labelled for VoiceOver; sliders report
  values in K and %; full keyboard navigation.
- **Global hotkeys:** Carbon `RegisterEventHotKey` (sandbox-safe, no
  Accessibility permission). Defaults for: emergency reset, toggle disable,
  warmer/cooler, brighter/dimmer, toggle deep red. Rebindable.
- **Persistence:** one versioned JSON document (`schemaVersion` plus migrations)
  in Application Support (the container in the sandboxed build), written
  atomically. Per-display entries are keyed by the stable display key.
- **Launch at login:** `SMAppService.mainApp`.
- **App exceptions:** `NSWorkspace.didActivateApplicationNotification`; while
  a listed app is frontmost, adjustments go to the neutral state on all
  displays.

### 6.7 Package layout (indicative)

```
Package.swift
Sources/
  NachtlichtCore/        pure: colour math, solar, schedule, state machine, config + migration
  NachtlichtPlatform/    CG/AppKit: display registry, renderers, system events, hotkeys, persistence I/O
  NachtlichtUI/          SwiftUI/AppKit views, app model
  NachtlichtExtended/    private APIs (ALS, backlight) — linked only by the Extended app
  Nachtlicht/            @main, standard app
  NachtlichtExtendedApp/ @main, extended app
Tests/
  NachtlichtCoreTests/  NachtlichtPlatformTests/ (with test doubles)
scripts/
  build-app.sh           --flavour standard|extended --sandbox --sign <identity>
docs/
  superpowers/specs/  decisions/ (short ADRs)  manual-verification.md
```

No third-party dependencies are planned. Test framework: Swift Testing.

## 7. Testing and verification

Automated (`swift test`): colour math (known Kelvin points, monotonicity, floor
never violated), perceptual brightness, solar times against NOAA reference
values for several latitudes, schedule at midnight and DST boundaries (spring
gap, autumn repeat), time-zone change, override expiry, exception priority
transitions, config round-trip and migration, display lifecycle with fake
registry and renderer.

Manual (`docs/manual-verification.md`): a checklist run on the target Mac for
each milestone. Covers visible colour and dimming, deep red, sleep/wake,
lock/unlock, external display plug/unplug, full-screen apps and Spaces,
screenshots and recordings (overlay must not appear), Night Shift and True Tone
interaction, HDR content on an external display if available, and crash
recovery. A passing unit test or a successful API call is never evidence of
correct visible output.

Performance: measure idle CPU, wake-ups and memory with `top`/`xctrace` in M4
and record the numbers (targets: ~0 % idle CPU, no periodic wake-ups while
stable, memory in the tens of MB).

## 7a. Signing and distribution (builder's call)

M1–M3 builds are ad-hoc signed (`codesign -s -`) and installed to
`/Applications` for daily use; launch at login and the sandbox are tested on
these builds. `build-app.sh` accepts an optional signing identity.
Developer ID notarization and App Store submission are M4 work and depend on
the owner having a paid developer account. They are out of scope for M1–M3.

## 8. Left to the builder

Exact default hotkeys; default profile values and transition lengths; the step
threshold for schedule transitions; the ambient smoothing constants; the bundle
identifier prefix; whether the Extended build is sandboxed; the visual design
of the popover within macOS conventions; the ADR format; the open-source
license (decided with the owner in M4). Reuse of MIT code (Dimit, Abendrot) is
allowed with attribution; GPL code is not copied.
