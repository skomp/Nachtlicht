# Nachtlicht

A macOS menu bar app that warms and dims your display in the evening. It sets
the display's gamma tables: a temperature slider (500 K to 6500 K, nominal
Kelvin) and a brightness slider with a safety floor so the screen never goes
unreadable.

Requires Apple Silicon and macOS 26 or later. Free and open source (MIT).

<p align="center">
  <img src="docs/images/popover.png" width="302" alt="The Nachtlicht popover during a manual change: the Nachtlicht switch on, Evening to Night, Follow schedule on and paused until 21:15 with Resume, temperature, brightness and deep red sliders, Save to Night, Other lights with the MagSafe LED switch and Keyboard Light Settings, and the rows Turn off for, Settings and Quit">
</p>

Screenshots never show the tint: macOS applies the colour after it captures
the screen.

## How it differs from other tools

Turn Night Shift off and quit f.lux while using Nachtlicht. They also change
the display's colour and will fight with it.

|  | Night Shift | f.lux | Sundown | Nachtlicht |
|---|---|---|---|---|
| Warmest setting | a slider, no Kelvin given | 1200 K | 500 K | 500 K, plus deep red |
| Dims below the hardware minimum | no | only "dim on disable" | yes | yes, with a safety floor |
| Profiles per day | one on/off window | yes | presets, stepped | four, anchored to sun, clock, bedtime or wake |
| Pause for an app | no | yes | not mentioned | yes |
| Ambient light, flicker reduction | no | no | flicker-free mode | Extended build |
| Latest Mac release | ships with macOS | v42.2, June 2023 | supports macOS 26 | supports macOS 26 |
| Price | free, built in | free for personal use | $5/month, $39/year or $79 once | free |
| Source code | closed | closed | closed | open, MIT |

The other columns come from the vendors' own pages, read in December 2026.

**Night Shift** is built in and needs nothing installed. That is its whole
advantage. It has one slider and one schedule window. It cannot dim,
Apple gives no Kelvin value for its warmest setting, and it has no deep red
and no app exceptions. On external displays it depends on
the display.

**f.lux** set the standard: fades that start at sunset and run past bedtime,
per-app disable, and the Darkroom mode. Nachtlicht copies its fade model on
purpose. But its Mac build has not changed since June 2023 (v42.2, whose own
notes say multiple displays do not work on Ventura), its warmest preset is
1200 K, and it does not dim in normal use. It is closed source.

**Sundown** is the app Nachtlicht is most like, and it was the main reference
when Nachtlicht was designed: 500 K, real dimming, a flicker-free mode that
holds the backlight and dims through the colour tables. All of that is fine.
The price is not. It costs $5 a month, $39 a year, or $79 once for two
computers. That is subscription pricing for something that writes 1024
numbers into a gamma table a few times an evening, a job macOS has offered
as one public function call since 2001. For $79 you could buy a warm desk
lamp and still have money left over for a dimmer switch. Nachtlicht does the
same job for nothing, and you can read every line of how it does it.

What Nachtlicht does not do: it has no Intel or pre-macOS 26 support, its
releases are not notarised, and its Extended features rely on private macOS
interfaces that were measured on one Mac.

## Install

There are two builds. Both need Apple Silicon and macOS 26 or later.

- **Nachtlicht** is the standard build. It is sandboxed and uses only public
  macOS interfaces.
- **Nachtlicht Extended** adds ambient light and flicker reduction. It uses
  private macOS interfaces, measured only on a MacBook Air M5, so it is not
  sandboxed.

Releases are ad-hoc signed and not notarised (there is no Apple Developer ID
yet), so macOS blocks the first open. Every file has a `.sha256` next to it;
check a download in the folder that holds both files with
`shasum -a 256 -c <file>.sha256`.

### Installing either build

1. Download `Nachtlicht-<version>.pkg` (standard) or
   `Nachtlicht-Extended-<version>.pkg` from GitHub Releases.
2. Open it. macOS says it cannot verify the package. Press Done.
3. Open System Settings > Privacy & Security, press Open Anyway next to the
   package and confirm. Follow the installer steps. It installs
   `/Applications/Nachtlicht.app` or `/Applications/Nachtlicht Extended.app`.
4. Start the app from Applications. A menu bar icon appears.

The Extended installer has one option, off by default: on its "Installation Type"
step, tick **MagSafe LED control** to let Nachtlicht turn the MagSafe LED off at
night while charging continues. It installs a small helper that runs as root
(`/Library/PrivilegedHelperTools/io.github.skomp.nachtlicht.led-helper` and its
launch daemon `/Library/LaunchDaemons/io.github.skomp.nachtlicht.led-helper.plist`).
Without it, Nachtlicht shows no MagSafe controls. To add it later, run the
installer again and tick the option.

If the app is running, the installer quits it first, which restores the
colours (and, for Extended, the backlight), and starts it again when the
install is done. If it cannot quit within 10 s, the install fails. The installer window
shows only a generic failure; the reason is in `/var/log/install.log`. Quit
the app and install again.

Run only one of the two builds at a time: both set the display's colour.
Because each release is signed ad hoc, macOS may ask again for location
access after an update.

If you ran an earlier test build of the standard app, run
`scripts/migrate-config.sh` to copy its settings from the old container
(`local.nachtlicht.app`) to the new one (`io.github.skomp.nachtlicht`). Start
the new Nachtlicht once first. Try `--dry-run` to see what it would do.
Terminal may need permission to access other apps' data. Extended settings
stay where they are and need no migration.

## Using it

- Open the menu bar icon to set temperature, brightness and deep red. The
  popover looks like a Control Center module: the switch beside "Nachtlicht"
  turns it on and off (off stays off until you switch it on), and the line
  under it names the profile on screen or says "Off until 22:15".
- "Turn off for" offers 15 minutes, 1 hour and Until tomorrow (next 06:00).
  While off, the sliders stay usable but dimmed; changes apply when it is on
  again.
- Under the sliders, **Other lights** has **Keyboard Light Settings… ↗**,
  which opens System Settings > Keyboard (keyboard brightness and "turn off
  after inactivity"). Nachtlicht never changes the keyboard light itself.
  With MagSafe LED control installed (Extended, see Install), the section also
  has a **MagSafe LED** switch: on means lit, as macOS shows it; off turns the
  LED off while charging continues. It works like the sliders: while Follow
  schedule is on, a change is a manual override (same expiry, same Resume,
  and "Save to <profile>" keeps it); with Follow schedule off it simply holds.
- The safety floor defaults to 3 % and can be set from 1 % to 20 %.
- Holding Shift while launching starts Nachtlicht disabled (this is saved).

### Schedule

Switch Follow schedule on to follow a daily schedule of four profiles. Each profile
has its own temperature, brightness and deep red, a start and a fade time. A
fade starts at its anchor and runs over the profile's fade time, as in f.lux.
Settings > Schedule starts with today's schedule as a coloured bar (each moment
in the colour white has on screen then), a line for now, and a sentence saying
what is on screen. Below it each profile has a tab (Morning, Day, Evening,
Night); the tab of the profile on screen now is marked "· now" and is the one
that opens (during a fade, the profile being faded into). Each tab ends with
"On screen now: …" and a **Use current settings** button. It copies the
temperature, brightness and deep red of a manual override (or of Manual mode)
into that profile, never its start or fade. Saving into the profile on screen
ends the override; during that profile's fade, the override stays until the
fade has finished, so the screen does not jump. The button is off when there
is no manual override and Follow schedule is on, or when the values already match.
With MagSafe LED control installed (Extended), each profile also has
**Turn off MagSafe LED** ("charging continues"); it is on for Night and off for
the others by default. The LED goes off at the start of the fade into such a
profile and comes back at the end of the fade into one without it. Turning
Nachtlicht off, quitting it, or a crash hands the LED back to macOS, and the
helper switches it off again after you replug the cable while a profile wants
it off. **Use current settings** and "Save to <profile>" also copy an LED
setting you made in the popover.
Moving a temperature, brightness or deep red slider of the
profile on screen changes it directly. Moving one of another profile, or while a manual
adjustment, a disable or an exception app is in front of the schedule, shows
that profile with a countdown banner until 6 seconds after the last change; the
banner's Stop preview button and closing Settings end it at once.
Defaults:

| Profile | Starts at | Fade |
|---------|-----------|------|
| Morning | wake time (07:00) | 30 min |
| Day | sunrise | 60 min |
| Evening | sunset | 60 min |
| Night | bedtime 23:00 − 60 min = 22:00 | 45 min |

Anchors can be sunrise, sunset, a clock time, bedtime or wake, each with an
offset. Without a location, or in polar day or night, sunrise is 07:00 and
sunset is 19:00. A profile is skipped on a day when its start is at or after
the next profile's start (for example Morning in summer, when sunrise comes
before wake time); Settings then shows "Skipped today (…)". The rules are in
`docs/decisions/0002-schedule-semantics.md`.

<p align="center">
  <img src="docs/images/settings-schedule.png" width="480" alt="Settings, Schedule tab: today's schedule as a coloured bar with a line for now and Resume schedule, bedtime and wake time, and the profile tabs Morning, Day, Evening and Night with Night selected: start, offset, transition and temperature">
</p>

### Manual overrides

While Follow schedule is on, moving a slider creates a manual override. The
popover then says "Paused until …" under Follow schedule, with
a Resume button, and offers "Save to <profile>" to keep the values in the
profile on screen. The override lasts until the next profile, 1 h, 3 h, or
until you press Resume; General settings chooses which. "Until the next profile"
means until the next profile's fade has finished, so the screen never jumps
back to the profile it is leaving. Switching Follow schedule off returns to Manual
mode.

### Starting the next profile early

Woke up before your wake time? While the schedule is in charge, the Follow
schedule card names the next profile ("Morning at 07:00") with a **Start now**
button. It fades from what is on screen into that profile over the profile's
own fade time (30 minutes for Morning by default), then keeps that profile.
When the profile's normal fade would have finished, the schedule takes over
again; it shows the same values then, so nothing jumps. Only that one profile
comes early; the others keep their times. Meanwhile the card says "Morning
started early" with Resume, which goes straight back to the schedule. Moving a
slider turns it into a normal manual override. A shortcut for it can be set in
Settings > Shortcuts.

### Location and privacy

Location is optional. Enter it by hand or press "Use current location". It is
used only to compute sunrise and sunset on the Mac. Coordinates are rounded to
2 decimals (about 1 km). Nothing leaves the Mac, and the app has no network
access. Ad-hoc signing may make macOS ask for location permission again after
each rebuild.

### Launch at login

Turn on "Launch at login" in General settings. The app then starts with the
right profile after you log in. The tint is re-applied after sleep, wake,
unlock, display changes and time zone changes.

### Displays

Settings > Displays lists every connected display and every one remembered.

- "Sync displays" (on by default) gives every display the same settings. Turn
  it off to set a display on its own: pick it in the popover, then use the
  sliders. The popover shows its Display row only when more than one
  display is online and Sync is off.
- Renderer: Automatic, Gamma table or Overlay. A display that gamma cannot
  drive uses the overlay, a click-through dimming window. The overlay dims and
  tints but cannot remove blue light, so it is weaker than gamma. It is hidden
  from screenshots.
- "Exclude from adjustments" keeps a display neutral.
- Settings are kept per display (by its UUID) and return when it is plugged in
  again. "Forget" removes an unplugged display.

### App exceptions

Settings > Exceptions lists apps that pause Nachtlicht. While one is in front,
all displays are neutral. When you switch away, the current profile fades
back. Priority, highest first: disabled, app exception, excluded display,
manual override, schedule or manual mode.

### Shortcuts

Settings > Shortcuts rebinds them. A shortcut needs ⌃ or ⌥ (⌘ alone is
refused). Defaults:

| Action | Shortcut |
|--------|----------|
| Emergency reset | ⌃⌥⌘0 |
| Enable or disable | ⌃⌥⌘P |
| Warmer | ⌃⌥⌘← |
| Cooler | ⌃⌥⌘→ |
| Brighter | ⌃⌥⌘↑ |
| Dimmer | ⌃⌥⌘↓ |
| Toggle deep red | ⌃⌥⌘D |
| Start next phase | none (set your own) |

A step is 25 mired for temperature and 5 points for brightness. If another
app already uses a combo, the row says "Unavailable".

### Ambient light and flicker reduction (Extended build only)

These features use private macOS interfaces, so they exist only in the
Extended build. The standard build has no "Ambient & Backlight" tab.

<p align="center">
  <img src="docs/images/settings-ambient.png" width="480" alt="Settings, Ambient &amp; Backlight tab: room light adaptation with dark-room, bright-room and sensitivity sliders, and flicker reduction with a fixed backlight level">
</p>

- Ambient light: the screen dims in a dark room. Settings > Ambient & Backlight
  sets the dark-room and bright-room brightness and the sensitivity (the lux at
  which full brightness is reached, 50 to 1000). The sensor is read every
  1.5 s, only while this is on and the displays are awake. The change is slow
  and gentle, and the safety floor still applies.
- Flicker reduction: Nachtlicht holds the built-in display's backlight at a
  fixed level (10 % to 100 %) and dims through the colour tables instead. Pick a
  level at or above your usual brightness; below it the screen gets dimmer. The
  brightness keys move the fixed level, and it stays there. The previous level
  returns when you turn the mode off, disable Nachtlicht, press the emergency
  reset or quit. After a crash it returns at the next launch.
- Honest note: whether this display flickers at low brightness has not been
  measured, so this mode makes no promise that it helps. The compensation
  assumes light is proportional to the backlight level; that is also
  unmeasured, so check the result by eye. At very low brightness the safety
  floor limits the compensation, so the held screen can look a little brighter
  than before.
- Turn auto-brightness off while the backlight is held. The system drifts the
  level by a few percent. During a slow drift each notification moves the
  level by less than the 0.002 tolerance, so Nachtlicht's settle window closes
  about every 0.5 s and it puts the level back repeatedly while the drift goes
  on, not only once it settles. What stays visible is the step of up to 0.5 s
  between re-pins.
- The flicker reduction section appears only on Macs with a built-in display
  panel. A MacBook in clamshell mode keeps it.
- Watching pauses while the Mac or display sleeps and resumes about 2 s after
  wake. If the built-in panel level cannot be read (lid closed with an external
  display), your saved level is kept and restored when it can be read again.

### Emergency reset: ⌃⌥⌘0

Press Control-Option-Command-0 to restore the display at once. This also
disables Nachtlicht and removes any overlay. The emergency reset cannot be
unbound. If your own binding for it is unavailable, ⌃⌥⌘0 is used instead.
If the app crashes or is force-quit, macOS restores the display by itself.

### Settings

Sandboxed standard build:
`~/Library/Containers/io.github.skomp.nachtlicht/Data/Library/Application Support/Nachtlicht/config.json`

Unsandboxed (Extended): `~/Library/Application Support/Nachtlicht/config.json`

A corrupt or newer-schema file is copied to `config.json.corrupt` and defaults
are used; the next save overwrites `config.json`.

## Recovering a dark screen

Try these in order:

1. Press ⌃⌥⌘0, the emergency reset (see below).
2. Hold Shift while launching Nachtlicht. It starts disabled.
3. Quit Nachtlicht, then delete or rename `config.json` (path under
   "Settings"). It starts with defaults.
4. Force quit Nachtlicht. macOS restores the display.

After a config that could not be read, the popover shows a notice. Press
Dismiss to hide it.

## Uninstall

1. In Settings, turn off Launch at login. Then quit Nachtlicht from its menu.
2. Delete `/Applications/Nachtlicht.app` or
   `/Applications/Nachtlicht Extended.app`.
3. Delete `~/Library/Application Support/Nachtlicht/` (the standard build:
   `~/Library/Containers/io.github.skomp.nachtlicht/`).
4. Optional, to clear the installer record:
   `pkgutil --forget io.github.skomp.nachtlicht.pkg` (standard) or
   `pkgutil --forget io.github.skomp.nachtlicht.extended.pkg`
5. If you installed MagSafe LED control (Extended), remove the helper. Stopping
   it hands the LED back to macOS:

   ```sh
   sudo launchctl bootout system/io.github.skomp.nachtlicht.led-helper
   sudo rm /Library/LaunchDaemons/io.github.skomp.nachtlicht.led-helper.plist
   sudo rm /Library/PrivilegedHelperTools/io.github.skomp.nachtlicht.led-helper
   sudo pkgutil --forget io.github.skomp.nachtlicht.extended.led-helper.pkg
   ```

## Known limitations

- Both builds are ad-hoc signed and not notarised, so macOS blocks the first
  open (see "Install").
- Overlay tint gap: if a display switches from gamma to the overlay and
  clearing its old tint fails, the old tint stays under the overlay until the
  next apply. The emergency reset clears it.
- Flicker reduction and ambient light rely on private interfaces measured on
  one Mac; they may not work on others or after a macOS update.

## Development

Building from source, running the tests, the architecture decisions and the
release steps are in [docs/development.md](docs/development.md). In short:

```sh
scripts/build-app.sh --install   # build and copy to /Applications
swift test                       # run the tests
```

## Licence

MIT — see [LICENSE](LICENSE).
