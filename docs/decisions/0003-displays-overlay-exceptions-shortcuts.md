# 0003: Displays, overlay fallback, app exceptions and shortcuts

Status: accepted (M3a)

## Context
M3a adds per-display settings, a fallback for displays that gamma cannot drive, app exceptions and rebindable shortcuts. This record covers the decisions that shape them.

## Overlay renderer
Some displays cannot be driven by gamma tables (capacity 0, unreadable or black base table). They still need dimming and warming.

- A borderless, click-through window per display (`.screenSaver` level, all Spaces, `sharingType = .none`) dims and tints the display. `RoutedOutput` picks gamma or overlay per display; `route(for:choice:)` is pure.
- Overlay when the choice is `.overlay`, or when gamma cannot drive the display (automatic, or forced gamma, which would do nothing there).
- One window colour C at alpha a. Alpha blending and the gamma table both act on encoded values, so per channel the screen shows `(1 - a) * x + a * C` for encoded input x. The gains are the factors the table applies to encoded white, so the target is a composite white equal to the gains. (Luminance is linear in the gains; the visible light of an encoded value is about its 2.2 power, which does not change this blend.)
- White shows as `(1 - a) + lift` and black as `lift = a * C`. Hard limits (ruling M3-5): a <= 0.85 and lift <= 0.15 per channel. So white lies in [1 - a, 1 - a + 0.15] per channel.
- Mapping: `a = min(1 - min(gains), 0.85)`; `lift = clamp(gains - (1 - a), 0, 0.15)`; `C = lift / a`. Exact when the limits allow; otherwise warmth is kept over brightness. Identity gives alpha 0 and hides the window.
- Achieved composites: 6500 K at 0.6: grey, white about 0.6, black lift 0. 1900 K at 0.6 (gains 0.60, 0.154, 0): white (0.30, 0.154, 0.15), black (0.15, 0.004, 0). Blue/red is 0.50 and red is 0.30. The requested blue/red <= 0.35 together with red >= 0.45 is impossible under the limits: blue >= 1 - a >= 0.15 and red <= 1 - a + 0.15 <= 0.30 give blue/red >= 0.5 at best. Gamma reaches 0 % blue; the overlay cannot.
- Windows are created lazily at the first non-identity `show`. With every display on gamma no window exists, and behaviour equals M2.
- A display routed to the overlay gets identity in the gamma plan. Switching overlay to gamma hides the window.

### Consequences
The overlay cannot dim below 15% of white and cannot remove blue; it is a weaker warm filter than gamma. Windows do not appear in screenshots or screen sharing (`sharingType = .none`).

## Stable display keys
- A display is keyed by its UUID when that UUID is unique among the online displays.
- A display with no UUID, or one whose UUID another online display shares, gets `id-<CGDirectDisplayID>`. The keys are deterministic for the current set of displays.
- Per-display settings (renderer, excluded, override, remembered name) are stored under this key in `config.json`, so they survive unplug and re-plug. Rearranging displays changes nothing, because the key does not depend on position.
- A fallback `id-<ID>` key can change when macOS hands out a new display ID. The settings then start again for that display. This is accepted: it only affects displays without a usable UUID.

## Routing rule
- `route(for:choice:)` is pure. The renderer choice is Automatic, Gamma table or Overlay.
- Overlay when the choice is Overlay. Gamma when the display can be driven by gamma and the choice is Automatic or Gamma. A display that gamma cannot drive uses the overlay even when Gamma table is chosen, because gamma would do nothing there.
- A display routed to the overlay gets identity gains in the gamma plan, so the two never both tint it.

### A failed gamma set is retried, not routed to the overlay
- Deviation from the design spec §6.3, which chooses the overlay automatically on "capacity 0 or a set error". M3a routes automatically only on capacity 0 or an unusable base table. When `CGSetDisplayTransferByTable` fails, the failure is logged, the display's last applied gains are forgotten, and the next apply writes again.
- Why: a set error is often transient (sleep, reconfiguration). Switching renderers on one would flip the display between gamma and overlay, and it would need state that outlives a reload. It also cannot detect the case that matters most, the M5 Pro/Max bug, where the set succeeds and shows nothing.
- It fails safe: a failed set changes nothing on screen, so the display stays untinted (never darker than intended). The safety floor is not at risk.
- The manual choice covers it: when a display does not warm, the user picks Overlay for it in Settings → Displays.
- Known gap (review M-3): when a display moves from gamma to the overlay and the identity write for it fails while other displays stay tinted, the old tint stays under the overlay until the next apply retries the write. A guard needs `apply` to report per-display success, a protocol change, so it is not cheap. M4 (Ruling P7) keeps the gap documented and does not fix it. The emergency reset clears it, and the README lists it under known limitations.

## Priority
Highest first:
1. Disabled: every display is neutral.
2. App exception: while an excepted app is in front, every display is neutral.
3. Excluded display: that display is neutral.
4. Override: the display's own override when sync is off, else the global one.
5. Schedule, or manual mode.

Leaving an exception or re-enabling is a jump, so it animates (0.6 s). The current profile is then re-applied. Switching between other apps changes no gains and applies nothing.
An exception matches the frontmost app by exact bundle ID.

## Remembering displays
- Displays are remembered on a reload (connect, disconnect, wake), not at launch. A launch must not rewrite `config.json` (Ruling M3-9).
- The Displays tab lists what is online plus what is remembered. A remembered display that is offline shows as "(not connected)" and has a Forget button.
- Before the model handles an event that edits a display, such as a renderer, exclusion or a per-display slider, it sends `rememberDisplay` for an online display that is not yet remembered. The entry then has the real name and not its key (Ruling M3-12).

## Hotkeys
- Registration unregisters everything, then registers the emergency reset first and the rest in `ShortcutAction` order. A failure of one does not stop the others.
- The emergency reset cannot be unbound. If its binding is missing, has no usable modifier or fails to register, it falls back once to the default ⌃⌥⌘0 (Ruling M3-7). It counts as failed only if the default also fails. Settings shows "Your shortcut is unavailable; using ⌃⌥⌘0" for the fallback.
- `HotKeyCenter` rejects a combo without ⌃, ⌥ or ⌘, and a combo another action already holds. A rejected action shows "Unavailable". A combo that another app holds fails at Carbon and shows the same. An action whose combo the emergency reset holds (for example its ⌃⌥⌘0 fallback) shows "Unavailable — used by the emergency reset" instead.
- If the Carbon event handler cannot be installed, hotkeys would register but never fire. Every action is then reported as failed and logged, so the popover shows "Emergency shortcut unavailable".
- The recorder is stricter (Ruling M3-13). It rejects a combo without ⌃, ⌥ or ⌘, a combo with ⌘ but no ⌃ or ⌥ (⌘ or ⌘⇧ alone would take shortcuts such as ⌘W and ⌘Q), and a combo bound to another action. The cost is that ⌘-only global hotkeys cannot be bound.
- While a recorder records, all hotkeys except the emergency reset are suspended, so a combo bound to another action reaches the recorder. Recording ends, and the hotkeys return, when the key is accepted, on Esc, when Clear is pressed, when the tab disappears, when the Settings window resigns key or the app resigns active (opening the popover does this).
- Defaults, all with ⌃⌥⌘: 0 emergency reset, P enable or disable, ← warmer, → cooler, ↑ brighter, ↓ dimmer, D toggle deep red.

## Step semantics
- Warmer and cooler move the temperature by 25 mired, so the steps feel even across the range. The result is clamped to 500 K to 6500 K.
- Brighter and dimmer move brightness by 5 percentage points, clamped to 0 to 1 (the safety floor still applies in Core).
- Deep red toggles between 0 and 1.
- Enable or disable toggles: it enables when disabled, else it disables indefinitely (Ruling M3-8).
- Steps act like the sliders. In manual mode they edit the manual settings. In automatic mode they create or edit an override. With sync off they edit the selected display (the menu bar display by default), as the popover sliders do (Ruling M3-11). Steps animate; slider drags and the emergency reset do not.
- Selecting a display in the popover changes no gains, so it never cuts a running fade (Ruling M3-10).
