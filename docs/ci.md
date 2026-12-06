# CI and release guide

Both workflows run only on manual trigger (`workflow_dispatch`) while the
repository is private. They run on a self-hosted macOS runner you register
yourself. Nothing here runs automatically.

## The `runner` input

`runs-on` is `${{ fromJSON(inputs.runner) }}`, so the input must be valid JSON.

- Default (self-hosted): `["self-hosted","macOS","ARM64"]`
- Hosted runner: type it **with the double quotes**: `"macos-latest"`.
  The bare word `macos-latest` is not JSON and the job fails at startup.

Via the CLI: `gh workflow run ci.yml -f runner='"macos-latest"'`.

## Registering the self-hosted runner

1. Use an Apple Silicon Mac on macOS 26 or later, with a **dedicated macOS
   user** that owns nothing else. The runner executes repository code and holds
   the signing keychain while a release runs.
2. Install Xcode with Swift 6.2 or later and the macOS 26 SDK, then select it:
   `sudo xcode-select -s /Applications/Xcode.app`. Check with `swift --version`.
3. Install the GitHub CLI (`gh`); the release job uses it to create the draft.
   The workflow checker (`scripts/tests/check_workflows.rb`) needs
   `/usr/bin/ruby`, which ships with macOS (Apple has deprecated it).
4. In the repository, open Settings, Actions, Runners, New self-hosted runner,
   choose macOS and ARM64, and follow the download and `./config.sh` steps.
   Keep the default labels `self-hosted`, `macOS`, `ARM64`.
5. Install it as a service: `./svc.sh install`, then `./svc.sh start`
   (run as the dedicated user).

## Signing material and secrets

Enter each secret with `gh secret set NAME` (it prompts for the value, or pipe
it in). Never put a secret in a file inside the repository.

| Secret | Content |
|---|---|
| `DEVELOPER_ID_CERT_P12` | base64 of a `.p12` holding **both** Developer ID certificates (Application and Installer) with their private keys |
| `DEVELOPER_ID_CERT_PASSWORD` | the password you set when exporting the `.p12` |
| `DEVELOPER_ID_IDENTITY` | full name of the Application certificate, e.g. `Developer ID Application: Name (TEAMID)` |
| `DEVELOPER_ID_INSTALLER_IDENTITY` | full name of the Installer certificate, e.g. `Developer ID Installer: Name (TEAMID)` |
| `NOTARY_KEY_P8` | base64 of the App Store Connect API key file (`AuthKey_XXXX.p8`) |
| `NOTARY_KEY_ID` | the key ID of that API key |
| `NOTARY_ISSUER_ID` | the issuer ID shown on the App Store Connect keys page |

### Exporting the `.p12`

In Keychain Access, select both Developer ID certificates (with their private
keys), choose Export, format `.p12`, and set a password. Then:

```
base64 -i cert.p12 | gh secret set DEVELOPER_ID_CERT_P12
gh secret set DEVELOPER_ID_CERT_PASSWORD
rm cert.p12
```

### App Store Connect API key

In App Store Connect, Users and Access, Integrations, App Store Connect API,
create a key. The **Developer** role is enough for notarization. Download the
`.p8` once (it cannot be fetched again), note the key ID and issuer ID, then:

```
base64 -i AuthKey_XXXX.p8 | gh secret set NOTARY_KEY_P8
gh secret set NOTARY_KEY_ID
gh secret set NOTARY_ISSUER_ID
```

## Running CI

Actions, CI, Run workflow. It runs `scripts/ci-check.sh` on a full-history
checkout, with a 30 minute limit.

## Release procedure

1. On `main`, with the work merged: `git tag v1.0.0 && git push origin v1.0.0`.
   Tags must match `vMAJOR.MINOR.PATCH`.
2. Actions, Release, Run workflow, enter the tag (`v1.0.0`). Leave `runner`
   alone on the self-hosted runner. The job stops at once, before checkout, if
   any of the seven secrets is empty, and names the empty ones.
3. The job runs the quality gate, signs both apps with a temporary keychain,
   notarizes and staples `Nachtlicht-Extended-<version>.pkg`, writes its
   `.sha256`, and creates a **draft** GitHub Release with both files. The
   keychain search list is restored and the temporary keychain deleted at the
   end, even on failure.
   Deviation from spec section 6.3 ("notarize and staple the Extended app"):
   the `.pkg`, not the `.app`, is notarized and stapled. The notarization of
   the package covers the signature of the app nested inside it, and apps
   installed by Installer carry no quarantine attribute, so Gatekeeper does not
   assess them again at first launch.
4. The sandboxed standard app is **not** attached to the release. It is a
   workflow artifact (`Nachtlicht-<version>-standard`, kept 7 days).
5. Open the draft, check the files and notes, then publish it.

If `gh release create` fails because a draft for the tag already exists, delete
that draft and run again.

## Before the repository goes public

**Remove the self-hosted runner first** (Settings, Actions, Runners, Remove, and
`./svc.sh stop && ./svc.sh uninstall` on the Mac). On a public repository a
pull request from a fork could otherwise run arbitrary code on your Mac.

Then either keep the manual triggers or add the `push` / `pull_request` lines
shown in the comment at the top of `ci.yml`, and switch `runner` to the hosted
runner by passing `"macos-latest"` (with quotes). Change the default in both
workflows if you want it permanent; `scripts/tests/check_workflows.rb` pins the
current default and must be updated with it. Check that the hosted image has
Xcode with Swift 6.2+ and the macOS 26 SDK.
