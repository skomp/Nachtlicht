# Spike: MagSafe LED and keyboard backlight (2026-12-07)

Measured on the owner's MacBook Air M5 (Mac17,4, macOS 27.2), with the owner
at the machine. Motivation: the MagSafe LED is bright and annoying in a room
where the owner sleeps, and charging must go on. The programs are in
`docs/spikes/2026-12-07-magsafe-led/`.

## MagSafe LED (SMC key `ACLC`)

- `ACLC` exists: type `ui8`, size 1, attributes `0xd4`. It is read and
  written through `AppleSMC` (`IOConnectCallStructMethod`, selector 2;
  command 9 key info, 5 read, 6 write). Source: `smcled.c`.
- **Reading works as a normal user. Writing needs root**: as the owner's
  user the write returned `kIOReturnNotPrivileged` (`0xe00002c1`). With
  `sudo` every write returned `kr=0x0 result=0`.
- Values, as the owner saw them with MagSafe charging at 44 %:

  | Write | LED | `ACLC` read back |
  |---|---|---|
  | `01` | off | `01` |
  | `03` | green | `03` |
  | `04` | amber | `04` |
  | `00` | amber (macOS decides) | `04` at once |

- **Charging continues with the LED off.** `IsCharging = Yes`,
  `NotChargingReason = 0` and `ExternalConnected = Yes` before and after
  every write.
- **macOS resets the LED on replug.** With `01` set, unplugging and plugging
  the cable back in gave amber and `ACLC = 04`.
- There is no brightness level, only off, green, amber and system control.
- Unverified: whether macOS also resets it when charging completes (amber to
  green), on sleep and wake, or on an optimised-charging pause.
- Without MagSafe connected, the key still reads `04`.

## Keyboard backlight (read-only)

- The private `CoreBrightness` framework has `KeyboardBrightnessClient`
  with 20 methods, among them `copyKeyboardBacklightIDs`,
  `brightnessForKeyboard:`, `setBrightness:forKeyboard:`,
  `setBrightness:fadeSpeed:commit:forKeyboard:`,
  `enableAutoBrightness:forKeyboard:`, `setIdleDimTime:forKeyboard:`,
  `suspendIdleDimming:forKeyboard:` and
  `registerNotificationForKeys:keyboardID:block:`. Source:
  `keyboard-probe.swift`.
- One built-in keyboard, ID `95158272`: brightness `0.22015534`,
  auto-brightness on, ambient feature available.
- The LEDs are white, so the keyboard can only be dimmed, never warmed.

### Write test (same day, later)

Program: `keyboard-write.swift`. Run while nobody typed, so macOS had the
keyboard idle-dimmed.

- Before: `brightnessForKeyboard` 0.0, auto-brightness on,
  `isBacklightDimmedOnKeyboard` **true**, `isBacklightSuppressedOnKeyboard`
  **true**. Idle dimming is set to 5 s on this Mac.
- First run without `suspendIdleDimming`: every set returned `true`, but the
  level read 0.0 throughout. While the keyboard is idle-dimmed, a set has no
  visible effect.
- Second run: `suspendIdleDimming:true` → dimmed false. Auto-brightness off,
  `setBrightness:0.6` → brightness 0.6, `backlightLevelForKeyboard` 8.836.
  `setBrightness:0.1 fadeSpeed:1000 commit:true` → 0.1 after the fade
  (`backlightLevel` 1.556 at 0.3 s; the fade looked done by then).
- Restore: `suspendIdleDimming:false`, level and auto-brightness set back;
  read back 0.0 and auto on, as before.

Consequences: Nachtlicht can set and fade the keyboard level. macOS's idle
dimming and ambient suppression still switch it off on top of that, which is
what the owner wants at night anyway; a held level only matters while typing.

## Consequences

- A MagSafe LED feature needs a root helper (an `SMAppService` launch daemon
  in the Extended build) and must write `01` again after each power-source
  change. Handing back to macOS is a write of `00`.
- No-software workaround: charging through a USB-C port has no LED.

### Level with "Adjust keyboard brightness in low light" on (same day)

Program: `keyboard-auto.swift`. Auto-brightness stayed **on**; idle dimming
suspended for the test. `setBrightness:0.6` → level 0.6 and
`backlightLevel` 8.836 at 0.5, 2 and 4 s; auto still on. Restored to 0.0, auto on.

So Nachtlicht does not need to switch the system's auto-brightness off to set
a level. Not measured: whether auto-brightness moves the level later, when
the room light changes. Nachtlicht leaves the system's keyboard settings
(auto-brightness, "turn off after inactivity") as they are.

### A level set while idle-dimmed (same day, owner typing on cue)

Program: `keyboard-idle.swift` (spoken cues; the owner typed when told).

- While typing, `brightnessForKeyboard` read **0.0**: the earlier write tests
  had "restored" a level read while the keyboard was dimmed, which is 0.0, so
  they had set the owner's keyboard to 0. The program restored 0.5 at the end;
  the owner's original level is lost.
- Keyboard dimmed → suspend idle dimming, set 0.9, unsuspend (0.3 s) → still
  dimmed, reads 0.0. Owner typed → **0.8897**. A level set while dimmed is
  remembered and shows on the next keypress.

Consequences for the design:

- **While dimmed, `brightnessForKeyboard` reads 0, not the stored level.** The
  class has no other getter (full method list: `backlightLevelForKeyboard:`,
  `brightnessForKeyboard:`, `idleDimTimeForKeyboard:`, `is…OnKeyboard:` flags,
  `setBrightness:…`, `setIdleDimTime:…`, `suspendIdleDimming:…`,
  `registerNotificationForKeys:keyboardID:block:`). The owner's level can only
  be learned while `isBacklightDimmedOnKeyboard` is false. Never save a
  level read while dimmed.
- Setting through `suspendIdleDimming:true` / set / `false` works while dimmed;
  no need to wait for a keypress.

### On hardware with the helper (owner, 2026-12-07, test pkg 1.0.91)

- LED off from the popover: dark, charging continues.
- Replug: the LED flashes briefly (macOS lights it), then the helper turns it
  off again. Works as intended.
- Quit and `kill -9`: the LED returns to system control (`ACLC` read back
  `04`, amber, after the kill; still charging).
- Not yet seen: charge to full (amber → green).
