# 0003: Overlay fallback renderer

Status: accepted (M3a)

## Context
Some displays cannot be driven by gamma tables (capacity 0, unreadable or black base table). They still need dimming and warming.

## Decision
- A borderless, click-through window per display (`.screenSaver` level, all Spaces, `sharingType = .none`) dims and tints the display. `RoutedOutput` picks gamma or overlay per display; `route(for:choice:)` is pure.
- Overlay when the choice is `.overlay`, or when gamma cannot drive the display (automatic, or forced gamma, which would do nothing there).
- Gains are gamma-table scales, so visible light is about gain^2.2. Dim alpha is `1 - luminance(gains)` (perceived light), black.
- Tint is a second layer, colour `(1, g/r, b/r)`, alpha `0.25 * (1 - min(g, b) / r)`.
- Dim alpha is capped at 0.85, and dim plus tint at 0.85, so the screen stays readable. Identity gives alpha 0 and hides the window.
- Windows are created lazily at the first non-identity `show`. With every display on gamma no window exists, and behaviour equals M2.
- A display routed to the overlay gets identity in the gamma plan. Switching overlay to gamma hides the window.

## Consequences
The overlay cannot dim below 15% of the light, so it cannot reach the gamma path's safety floor of 3%. Windows do not appear in screenshots or screen sharing (`sharingType = .none`).
