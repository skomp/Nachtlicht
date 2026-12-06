# Relaunch After Install Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Extended .pkg starts Nachtlicht Extended again after the install when it was running before.

**Architecture:** The preinstall records the uids of running copies in a file in `$INSTALLER_TEMP`; a new postinstall relaunches the app in each user's GUI session with `launchctl asuser`.

**Tech Stack:** bash 3.2, pkgbuild/productbuild, the scripts/tests harness.

**Spec:** docs/superpowers/specs/2026-12-06-pkg-relaunch-design.md

## Global Constraints

- Script tests never run a real relaunch and only stop processes they started (`NACHTLICHT_PREINSTALL_PROCESS` set to a test-only name).
- The postinstall always exits 0.
- Shared override: `NACHTLICHT_RELAUNCH_FILE`; default `$INSTALLER_TEMP/nachtlicht-relaunch-uids`.
- Dry-run lines, exact: `nothing to relaunch`; `would relaunch: <app> for <user> (uid <uid>)`.

## Review Focus

- Several users run the app at once (fast user switching): each gets it back, once.
- The installer runs as root: uid 0 must never be relaunched.
- A record left over from an earlier run must not cause a relaunch.
- Install to a non-boot volume: no relaunch.
- A relaunch failure (no GUI session, missing app) must not fail the install.

---

### Task 1: preinstall records the users

**Files:** Modify `scripts/pkg/preinstall`; Test `scripts/tests/test-preinstall.sh`

- [ ] Step 1: extend the test: dry run writes no record; a stale record is removed by a real run with nothing running; after stopping the test process the record holds exactly `$(id -u)`.
- [ ] Step 2: run `bash scripts/tests/test-preinstall.sh`. Expected: FAIL on the record checks.
- [ ] Step 3: implement as in the spec.
- [ ] Step 4: run it again. Expected: PASS.
- [ ] Step 5: commit.

### Task 2: postinstall relaunches, pkg ships it, texts

**Files:** Create `scripts/pkg/postinstall`, `scripts/tests/test-postinstall.sh`; Modify `scripts/build-pkg.sh`, `scripts/tests/test-build-pkg.sh`, `scripts/pkg/resources/conclusion.html`, `README.md`, `docs/manual-verification.md`

- [ ] Step 1: write `test-postinstall.sh` (dry runs): no file → `nothing to relaunch`; file with own uid, a duplicate, `0` and `junk` → exactly one `would relaunch` line for the own user; `$3=/Volumes/Other` → `nothing to relaunch`; dry run leaves the file; a real run with `NACHTLICHT_POSTINSTALL_APP` pointing to a missing path exits 0 and removes the file. Extend `test-build-pkg.sh`: `Scripts/postinstall` is executable.
- [ ] Step 2: run both. Expected: FAIL.
- [ ] Step 3: implement the postinstall and the build-pkg.sh copy; update the texts and add checklist item 89.
- [ ] Step 4: run `bash scripts/tests/run.sh`. Expected: all PASS.
- [ ] Step 5: commit.
