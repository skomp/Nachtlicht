# Development

How to build, test and release Nachtlicht. The user documentation is in the
[README](../README.md).

You need Apple Silicon, macOS 26 or later and Swift 6.2 (Xcode 26 or the
matching command-line tools).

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

Ad-hoc signing may make macOS ask for location permission again after each
rebuild.

## Tests

- `swift test` runs the Swift tests.
- `scripts/tests/run.sh` runs the shell tests for the scripts.
- `scripts/ci-check.sh` is the single quality gate that both GitHub workflows
  call. Run it before you push.

Checks that need a real display cannot be automated. They are in
[manual-verification.md](manual-verification.md), and
[manual-test-plan.md](manual-test-plan.md) puts the open items in a
practical order.

## Code layout

| Target | Contents |
|--------|----------|
| `NachtlichtCore` | Colour maths, schedule, app state, configuration, ambient filter and backlight pinning logic. Foundation only, no UI. |
| `NachtlichtPlatform` | Gamma tables, overlay, displays, location, shortcuts. |
| `NachtlichtUI` | Menu bar popover and Settings (SwiftUI and AppKit). |
| `NachtlichtExtended` | Ambient light and backlight, through private interfaces. |
| `Nachtlicht`, `NachtlichtExtendedApp` | The two app entry points. |

Only the Extended build links `NachtlichtExtended`.
`scripts/check-private-api.sh` fails if the standard build contains
private-interface strings.

## Scripts

| Script | Purpose |
|--------|---------|
| `build-app.sh` | Builds an `.app` bundle. |
| `build-pkg.sh` | Builds the installer package for a built app. |
| `notarize.sh` | Notarises and staples a package (needs a Developer ID). |
| `check-private-api.sh` | Checks that an executable has no private-interface strings. |
| `ci-check.sh` | The quality gate. |
| `measure.sh` | Samples CPU, wake-ups and memory of a running app; see [performance.md](performance.md). |
| `migrate-config.sh` | Copies settings from the old test-build container. |

## CI and releases

Both workflows run only on manual trigger. Releases are built locally and
signed ad hoc until a Developer ID exists. The steps, and the rules for a
public repository, are in [ci.md](ci.md). Release notes are in
[releases/](releases/).

## Design documents

- [product-brief.md](product-brief.md): the original brief.
- [decisions/](decisions/): architecture decision records (display
  manipulation, schedule semantics, displays and shortcuts, ambient light and
  flicker).
- [superpowers/specs/](superpowers/specs/) and
  [superpowers/plans/](superpowers/plans/): design specs and implementation
  plans, one per feature.
- [spikes/](spikes/): measurements made on real hardware before a decision.
- [performance.md](performance.md) and [accessibility.md](accessibility.md):
  recorded measurements and the accessibility audit.

## Conventions

- Work is tracked in GitHub issues on `skomp/Nachtlicht`.
- Commits and tags are signed.
- Develop each branch in its own git worktree; `main` stays clean.
