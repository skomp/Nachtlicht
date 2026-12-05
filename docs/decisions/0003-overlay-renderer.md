# 0003: Overlay fallback renderer

Status: accepted (M3a)

## Context
Some displays cannot be driven by gamma tables (capacity 0, unreadable or black base table). They still need dimming and warming.

## Decision
- A borderless, click-through window per display (`.screenSaver` level, all Spaces, `sharingType = .none`) dims and tints the display. `RoutedOutput` picks gamma or overlay per display; `route(for:choice:)` is pure.
- Overlay when the choice is `.overlay`, or when gamma cannot drive the display (automatic, or forced gamma, which would do nothing there).
- One window colour C at alpha a. Alpha blending and the gamma table both act on encoded values, so per channel the screen shows `(1 - a) * x + a * C` for encoded input x. The gains are the factors the table applies to encoded white, so the target is a composite white equal to the gains. (Luminance is linear in the gains; the visible light of an encoded value is about its 2.2 power, which does not change this blend.)
- White shows as `(1 - a) + lift` and black as `lift = a * C`. Hard limits (ruling M3-5): a <= 0.85 and lift <= 0.15 per channel. So white lies in [1 - a, 1 - a + 0.15] per channel.
- Mapping: `a = min(1 - min(gains), 0.85)`; `lift = clamp(gains - (1 - a), 0, 0.15)`; `C = lift / a`. Exact when the limits allow; otherwise warmth is kept over brightness. Identity gives alpha 0 and hides the window.
- Achieved composites: 6500 K at 0.6: grey, white about 0.6, black lift 0. 1900 K at 0.6 (gains 0.60, 0.154, 0): white (0.30, 0.154, 0.15), black (0.15, 0.004, 0). Blue/red is 0.50 and red is 0.30. The requested blue/red <= 0.35 together with red >= 0.45 is impossible under the limits: blue >= 1 - a >= 0.15 and red <= 1 - a + 0.15 <= 0.30 give blue/red >= 0.5 at best. Gamma reaches 0 % blue; the overlay cannot.
- Windows are created lazily at the first non-identity `show`. With every display on gamma no window exists, and behaviour equals M2.
- A display routed to the overlay gets identity in the gamma plan. Switching overlay to gamma hides the window.

## Consequences
The overlay cannot dim below 15% of white and cannot remove blue; it is a weaker warm filter than gamma. Windows do not appear in screenshots or screen sharing (`sharingType = .none`).
