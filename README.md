# Nachtlicht

A macOS menu bar app that warms and dims your display in the evening. It sets
the display's gamma tables: a temperature slider (500 K to 6500 K, nominal
Kelvin) and a brightness slider with a safety floor so the screen never goes
unreadable.

Requires macOS 26 and Swift 6.2.

## Build and install

```sh
scripts/build-app.sh                      # build/Nachtlicht.app (sandboxed, ad-hoc signed)
scripts/build-app.sh --flavour extended   # build/Nachtlicht Extended.app (unsandboxed)
scripts/build-app.sh --install            # also copy to /Applications
scripts/build-app.sh --help               # all options
```

The standard build is sandboxed by default; pass `--no-sandbox` to turn that
off. The extended build is unsandboxed by default. A sandboxed app must run
from its bundle; a bare sandboxed executable is killed by macOS.

Run the tests with `swift test`.

## Using it

- Open the menu bar icon to set temperature and brightness.
- Disable offers 15 min, 1 hour, Until tomorrow (next 06:00) and Indefinitely.
- The safety floor defaults to 3 % and can be set from 1 % to 20 %.
- Holding Shift while launching starts Nachtlicht disabled (this is saved).

### Emergency reset: ⌃⌥⌘0

Press Control-Option-Command-0 to restore the display at once. This also
disables Nachtlicht. If the app crashes or is force-quit, macOS restores the
display by itself.

### Settings

Sandboxed standard build:
`~/Library/Containers/local.nachtlicht.app/Data/Library/Application Support/Nachtlicht/config.json`

Unsandboxed: `~/Library/Application Support/Nachtlicht/config.json`

A corrupt or newer-schema file is copied to `config.json.corrupt` and defaults
are used; the next save overwrites `config.json`.

## Other tools

Turn Night Shift off and quit f.lux while using Nachtlicht. They also change
the display's colour and will fight with it.

## Known limitations (M1)

- No re-apply after sleep/wake or display changes yet (planned for M2). If the
  tint vanishes, toggle Disable and Enable.
- Ad-hoc signed only; the bundle ID prefix `local.nachtlicht` is temporary.

See `docs/manual-verification.md` for the on-device checklist.
