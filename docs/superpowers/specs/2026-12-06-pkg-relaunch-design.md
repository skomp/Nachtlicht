# Relaunch after install (Extended .pkg)

Short design. Approved by the owner on 2026-12-06 ("Yes" to building it).

## Intent

When someone installs or upgrades Nachtlicht Extended while it runs, the
installer already quits it (the preinstall sends SIGTERM so the app restores
the screen). Afterwards the app stays closed and the screen is untinted until
the person remembers to start it again. The installer should start it again
for them, but only when it was running before.

## Goals and non-goals

- Goal: an app that was running before the install runs again after it, for
  the same user, from `/Applications/Nachtlicht Extended.app`.
- Goal: an app that was not running stays closed.
- Non-goal: the standard (sandboxed) build; it has no installer.
- Anti-goal: a relaunch problem must never fail the install. No GUI session,
  a command-line or MDM install, an unknown user: skip quietly, exit 0.
- Anti-goal: starting the app as root or for a user who did not run it.

## Approaches

1. **preinstall records, postinstall relaunches (chosen).** The preinstall
   already finds the running copies. It also writes the uid of each to a file
   in `$INSTALLER_TEMP`, which Installer shares between the scripts of one
   install. A new postinstall reads the file and runs
   `launchctl asuser <uid> sudo -u <user> open -a <app>` per uid, so the app
   starts in that user's own GUI session.
2. **Distribution `<must-close>`.** Installer asks the person to quit the app
   and can quit it itself, but never starts it again. Rejected: no relaunch.
3. **The app relaunches itself** (a helper that waits for the new bundle).
   Rejected: more moving parts inside the app for a packaging concern.

## Design

- `scripts/pkg/preinstall`: the record file is
  `$NACHTLICHT_RELAUNCH_FILE`, or else `$INSTALLER_TEMP/nachtlicht-relaunch-uids`,
  or none when neither is set. A real run first removes any old file, then,
  when copies are running, writes their uids (`ps -o uid= -p <pid>`), unique,
  one per line, before it sends SIGTERM. A dry run writes nothing and keeps
  its output.
- `scripts/pkg/postinstall` (new, bash, no `set -e`, always exit 0):
  - reads and then removes the record file; no file or no uids: nothing;
  - skips when the target volume (`$3`) is set and is not `/`;
  - skips when the app (`$NACHTLICHT_POSTINSTALL_APP`, default
    `/Applications/Nachtlicht Extended.app`) is missing;
  - per uid: skip non-numeric and 0, skip a uid with no user name
    (`id -un`) or with no GUI session (`launchctl print gui/<uid>`), else
    relaunch as above;
  - `NACHTLICHT_POSTINSTALL_DRY_RUN=1` only reports: `nothing to relaunch`
    or one `would relaunch: <app> for <user> (uid <uid>)` line per uid, and
    leaves the file in place.
- `scripts/build-pkg.sh` ships the postinstall next to the preinstall.
- Texts: the installer's conclusion page, the README Install section and a
  new checklist item 89 say the app comes back by itself if it was running.

## Tests

Script tests only start processes they own (Ruling R1 of M4) and never run a
real relaunch. The postinstall test uses the dry run, plus one real run with
a missing app path, which must exit 0 and start nothing.

## Builder's calls

- The record file name and the `NACHTLICHT_RELAUNCH_FILE` override.
- Skipping a non-boot target volume.
- If Installer does not share `$INSTALLER_TEMP` as documented, the app just
  stays closed (today's behaviour); checklist item 89 catches it.

This lifts the M4 deferral "postinstall relaunch after v1.0.0".
