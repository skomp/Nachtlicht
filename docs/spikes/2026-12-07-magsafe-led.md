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
- **No write was tried.** The LEDs are white, so the keyboard can only be
  dimmed, never warmed.

## Consequences

- A MagSafe LED feature needs a root helper (an `SMAppService` launch daemon
  in the Extended build) and must write `01` again after each power-source
  change. Handing back to macOS is a write of `00`.
- No-software workaround: charging through a USB-C port has no LED.
