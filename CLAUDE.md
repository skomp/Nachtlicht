# Nachtlicht — notes for Claude sessions

- **Task tracking: GitHub issues** on `skomp/Nachtlicht` (decided 2026-12-07).
  Label every issue Claude creates `created-by-claude`.
- The repository is **public** (since 2026-12-07). Never register a self-hosted
  Actions runner for it; see `docs/ci.md`.
- Commits use the noreply identity `11364448+skomp@users.noreply.github.com`
  (set in this checkout's `.git/config`). History was rewritten on 2026-12-07
  to remove `Claude-Session:` trailers and hostname emails, and again the same
  evening to remove one from a file's contents (a plan document); v1.0.0 was
  re-tagged. Never add a `claude.ai/code/session_*` URL to a commit or
  document, and when checking for one, search file contents in every commit
  (`git grep` over `git rev-list --all`), not only commit messages.
- Releases are ad-hoc signed and built locally until a Developer ID exists:
  `docs/ci.md`, section "Ad-hoc release".
