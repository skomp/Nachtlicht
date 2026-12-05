# ADR 0001: Display manipulation approach

Status: accepted (2026-12-05)

## Context

Nachtlicht warms and dims the display. Target: MacBook Air M5 (Mac17,4),
built-in Liquid Retina (SDR), macOS 27.2; minimum deployment target macOS 26.
An M0 spike (throwaway code, not kept) tested the options on that machine.

## M0 spike results

| Question | Result |
|---|---|
| `CGSetDisplayTransferByTable` changes visible output | Yes: warm, candle, pure red (G=B=0), dimming. Capacity 1024 entries. |
| Table dimming goes below the backlight floor | Yes |
| Black overlay window plus gamma table together | Works |
| Process killed with SIGKILL while red | macOS restores the display automatically |
| Ambient light sensor readable | Yes, via private `IOHIDEventSystemClient` (usage page 0xFF00, usage 4, event type 12); responds within ~1 s |
| Gamma tables inside App Sandbox | Yes, same visible result |
| Linear table scaling to 30 % | Looks much darker than 30 %: scaling encoded values scales light by about s^2.2, so brightness must be mapped perceptually |

## Decisions

1. **Gamma/transfer tables are the primary mechanism.** They are the only
   documented route that can suppress individual channels and dim below the
   backlight floor, and they are verified on the target.
2. **Overlay windows are the fallback.** They give dimming and tint only (they
   cannot remove blue or green) but work on displays that ignore gamma tables.
3. **Private ColorSync/CoreDisplay routes are not used.**
4. **Private APIs are allowed only for optional features** (ambient light
   sensor, built-in backlight control). They live solely in the
   `NachtlichtExtended` module, resolved at runtime with `dlopen`/`dlsym`, and
   the standard `Nachtlicht` executable does not link that module.
5. **Two builds from one Swift package:** `Nachtlicht` (no private APIs,
   sandboxed, App Store-ready) and `Nachtlicht Extended`.
6. **Brightness is mapped perceptually**, not by linear table scaling.

## Known risk

On M5 Pro, M5 Max and MacBook Neo, gamma calls return success and read back
correctly but have no visible effect (Apple forum threads 819331, 795074; open
bug FB22273730, still present in 27.2.1). Readback cannot detect this, so the
app needs the overlay fallback and a user-visible way to select it. Other
reports: tables reset on login, display connect/disconnect and
reference-mode changes; on XDR panels in EDR mode the table scales the whole
EDR range.

## Consequences

- The app must reapply tables on display and session events.
- Safety and recovery rely on macOS restoring tables when the process dies.
- The Extended flavour may be unsandboxed; the standard one must stay clean of
  private symbols.
